package rede

import (
	"bufio"
	"context"
	"crypto/tls"
	"encoding/json"
	"errors"
	"log/slog"
	"net"
	"sync"
	"time"

	"fantasy/servidor/internal/auditoria"
	"fantasy/servidor/internal/auth"
	"fantasy/servidor/internal/jogo"
	"fantasy/servidor/internal/limite"
	"fantasy/servidor/internal/mundo"
	"fantasy/servidor/internal/personagem"
)

const (
	tempoHandshake    = 10 * time.Second // tempo para montar o TLS
	tempoOcioso       = 2 * time.Minute  // sem mensagens por 2 min = desconecta
	maxConexoesTotal  = 2000
	maxErrosProtocolo = 3 // mensagens malformadas antes de expulsar
)

type Servidor struct {
	auth      *auth.Servico
	pers      *personagem.Servico
	mundo     *mundo.Mundo
	audit     *auditoria.Registro
	tlsConfig *tls.Config
	maxPorIP  int

	limiteConexao *limite.Limitador // novas conexões por IP
	limiteLogin   *limite.Limitador // tentativas de login/registro por IP
	limiteMsg     *limite.Limitador // mensagens em geral por IP

	mu    sync.Mutex
	porIP map[string]int
	total int
}

func NovoServidor(a *auth.Servico, ps *personagem.Servico, mu *mundo.Mundo, au *auditoria.Registro, cert, chave string, maxPorIP int) (*Servidor, error) {
	par, err := tls.LoadX509KeyPair(cert, chave)
	if err != nil {
		return nil, err
	}
	return &Servidor{
		auth:  a,
		pers:  ps,
		mundo: mu,
		audit: au,
		tlsConfig: &tls.Config{
			Certificates: []tls.Certificate{par},
			MinVersion:   tls.VersionTLS13, // só a versão mais segura
		},
		maxPorIP:      maxPorIP,
		limiteConexao: limite.Novo(10, 20),   // rajada de 10, depois 20/min
		limiteLogin:   limite.Novo(10, 30),   // rajada de 10, depois 30/min
		limiteMsg:     limite.Novo(60, 1500), // ~25 mensagens/s (movimento incluso)
		porIP:         make(map[string]int),
	}, nil
}

// Escutar aceita conexões até o contexto ser cancelado (Ctrl+C).
func (s *Servidor) Escutar(ctx context.Context, endereco string) error {
	ln, err := tls.Listen("tcp", endereco, s.tlsConfig)
	if err != nil {
		return err
	}
	slog.Info("servidor escutando", "endereco", endereco)
	go func() { <-ctx.Done(); ln.Close() }()

	var wg sync.WaitGroup
	defer wg.Wait()
	for {
		conn, err := ln.Accept()
		if err != nil {
			if ctx.Err() != nil {
				return nil
			}
			slog.Warn("erro ao aceitar conexão", "erro", err)
			time.Sleep(50 * time.Millisecond)
			continue
		}
		ip := ipDe(conn)
		if !s.limiteConexao.Permitir(ip) || !s.reservar(ip) {
			s.audit.Anotar("conexao_recusada", 0, ip, map[string]any{"motivo": "limite"})
			conn.Close()
			continue
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			defer s.liberar(ip)
			s.atender(ctx, conn.(*tls.Conn), ip)
		}()
	}
}

func (s *Servidor) reservar(ip string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.total >= maxConexoesTotal || s.porIP[ip] >= s.maxPorIP {
		return false
	}
	s.total++
	s.porIP[ip]++
	return true
}

func (s *Servidor) liberar(ip string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.total--
	if s.porIP[ip]--; s.porIP[ip] <= 0 {
		delete(s.porIP, ip)
	}
}

// atender conversa com UM jogador do começo ao fim da conexão.
func (s *Servidor) atender(ctx context.Context, conn *tls.Conn, ip string) {
	defer conn.Close()
	conn.SetDeadline(time.Now().Add(tempoHandshake))
	if err := conn.HandshakeContext(ctx); err != nil {
		slog.Debug("handshake TLS falhou", "ip", ip, "erro", err)
		return
	}

	leitor := bufio.NewScanner(conn)
	leitor.Buffer(make([]byte, 0, 1024), TamanhoMaxMensagem)

	// Fila de saída: tudo que vai para o jogador passa por aqui, e uma rotina
	// separada escreve na rede. Se o jogador não der conta de receber (fila
	// cheia), as atualizações de posição dele são descartadas.
	saida := make(chan []byte, 64)
	fim := make(chan struct{})
	defer close(fim)
	enviar := func(b []byte) bool {
		select {
		case saida <- b:
			return true
		case <-fim:
			return false
		default:
			return false
		}
	}
	go func() {
		for {
			select {
			case <-fim:
				return
			case b := <-saida:
				conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
				if _, err := conn.Write(b); err != nil {
					conn.Close()
					return
				}
			}
		}
	}()

	var ultimoSeq uint64
	var contaID int64
	var personagemAtivo int64 // 0 = ainda na tela de seleção
	errosProtocolo := 0

	responder := func(r Resposta) bool {
		b, _ := json.Marshal(r)
		return enviar(append(b, '\n'))
	}

	// Ao desconectar: sai do mundo e salva onde o personagem estava.
	defer func() {
		if personagemAtivo == 0 {
			return
		}
		if ficha, ok := s.mundo.Sair(personagemAtivo); ok {
			c, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			if err := s.pers.Salvar(c, ficha); err != nil {
				slog.Error("falha ao salvar personagem", "personagem", personagemAtivo, "erro", err)
			}
			cancel()
			s.audit.Anotar("personagem_saiu", contaID, ip, map[string]any{"personagem": personagemAtivo})
		}
	}()

	for {
		conn.SetReadDeadline(time.Now().Add(tempoOcioso))
		if !leitor.Scan() {
			if errors.Is(leitor.Err(), bufio.ErrTooLong) {
				s.audit.Anotar("mensagem_grande_demais", contaID, ip, nil)
			}
			return
		}
		if !s.limiteMsg.Permitir(ip) {
			s.audit.Anotar("excesso_mensagens", contaID, ip, nil)
			responder(Resposta{Tipo: "erro", Erro: "muitas mensagens; desacelere"})
			return
		}

		var p Pedido
		if err := json.Unmarshal(leitor.Bytes(), &p); err != nil {
			errosProtocolo++
			if errosProtocolo >= maxErrosProtocolo {
				s.audit.Anotar("protocolo_invalido", contaID, ip, nil)
				return
			}
			responder(Resposta{Tipo: "erro", Erro: "mensagem inválida"})
			continue
		}
		// Proteção contra replay: seq tem que crescer sempre.
		if p.Seq <= ultimoSeq {
			s.audit.Anotar("replay_suspeito", contaID, ip, map[string]any{"seq": p.Seq, "ultimo": ultimoSeq})
			responder(Resposta{Seq: p.Seq, Tipo: "erro", Erro: "sequência inválida"})
			return
		}
		ultimoSeq = p.Seq

		r := Resposta{Seq: p.Seq, Tipo: p.Tipo}
		switch p.Tipo {
		case "ping":
			r.OK = true

		case "registrar", "entrar":
			if contaID != 0 {
				r.Erro = "você já entrou nesta conexão"
				break
			}
			if !s.limiteLogin.Permitir(ip) {
				s.audit.Anotar("excesso_tentativas_login", 0, ip, map[string]any{"usuario": p.Usuario})
				r.Erro = "muitas tentativas; aguarde um minuto"
				break
			}
			opCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
			if p.Tipo == "registrar" {
				id, err := s.auth.Registrar(opCtx, p.Usuario, p.Senha)
				r.OK, r.Erro = err == nil, mensagemErro(err)
				if err == nil {
					r.ContaID = id
					s.audit.Anotar("conta_criada", id, ip, map[string]any{"usuario": p.Usuario})
				}
			} else {
				id, token, err := s.auth.Entrar(opCtx, p.Usuario, p.Senha)
				r.OK, r.Erro = err == nil, mensagemErro(err)
				if err == nil {
					contaID, r.ContaID, r.Token = id, id, token
					s.audit.Anotar("login_ok", id, ip, nil)
				} else {
					s.audit.Anotar("login_falhou", id, ip, map[string]any{"usuario": p.Usuario, "motivo": err.Error()})
				}
			}
			cancel()

		case "classes":
			r.OK = true
			for _, id := range []string{"guerreiro", "mago", "sacerdote"} {
				if c, ok := jogo.Classes[id]; ok {
					r.Classes = append(r.Classes, c)
				}
			}

		case "listar_personagens", "criar_personagem", "escolher_personagem":
			if contaID == 0 {
				r.Erro = "faça login primeiro"
				break
			}
			if personagemAtivo != 0 {
				r.Erro = "você já está no jogo com um personagem"
				break
			}
			opCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
			var err error
			switch p.Tipo {
			case "listar_personagens":
				r.Personagens, err = s.pers.Listar(opCtx, contaID)
			case "criar_personagem":
				var novo personagem.Personagem
				novo, err = s.pers.Criar(opCtx, contaID, p.Nome, p.Classe)
				if err == nil {
					r.Personagem = &novo
					s.audit.Anotar("personagem_criado", contaID, ip,
						map[string]any{"personagem": novo.ID, "nome": novo.Nome, "classe": novo.Classe})
				}
			case "escolher_personagem":
				var escolhido personagem.Personagem
				escolhido, err = s.pers.Escolher(opCtx, contaID, p.PersonagemID)
				if err == nil {
					err = s.mundo.Entrar(escolhido.Dados(), enviar)
				}
				if err == nil {
					r.Personagem = &escolhido
					r.Mapa = s.mundo.Mapa
					personagemAtivo = escolhido.ID
					s.audit.Anotar("personagem_entrou", contaID, ip, map[string]any{"personagem": escolhido.ID})
				} else if errors.Is(err, personagem.ErrNaoEncontrado) {
					// Tentar usar personagem de outra conta é suspeito.
					s.audit.Anotar("personagem_alheio", contaID, ip, map[string]any{"personagem": p.PersonagemID})
				}
			}
			cancel()
			r.OK = err == nil
			r.Erro = mensagemErro(err)

		case "mover":
			if personagemAtivo == 0 {
				r.Erro = "escolha um personagem primeiro"
				break
			}
			if !s.mundo.DefinirIntencao(personagemAtivo, p.DX, p.DZ) {
				s.audit.Anotar("movimento_invalido", contaID, ip, map[string]any{"dx": p.DX, "dz": p.DZ})
				r.Erro = "movimento inválido"
				break
			}
			continue // movimento não tem resposta: o resultado chega no "estado"

		case "atacar", "usar_skill", "melhorar_skill", "usar_item", "equipar", "desequipar", "descartar",
			"falar_npc", "aceitar_missao", "entregar_missao", "abandonar_missao", "comprar", "reparar",
			"renascer", "grupo_convidar", "grupo_aceitar", "grupo_sair", "ficha":
			if personagemAtivo == 0 {
				r.Erro = "escolha um personagem primeiro"
				break
			}
			r.Dados, r.Erro = s.acaoJogo(personagemAtivo, p)
			r.OK = r.Erro == ""

		default:
			r.Erro = "tipo de mensagem desconhecido"
		}
		if !responder(r) {
			return
		}
	}
}

// Erros conhecidos vão para o jogador; erros internos (banco fora do ar etc.)
// viram uma mensagem genérica, para não vazar detalhes do servidor.
func mensagemErro(err error) string {
	switch {
	case err == nil:
		return ""
	case errors.Is(err, auth.ErrCredenciais), errors.Is(err, auth.ErrContaBloqueada),
		errors.Is(err, auth.ErrUsuarioInvalido), errors.Is(err, auth.ErrSenhaInvalida),
		errors.Is(err, auth.ErrUsuarioEmUso), personagem.ErroConhecido(err),
		errors.Is(err, mundo.ErrJaNoMundo):
		return err.Error()
	default:
		slog.Error("erro interno", "erro", err)
		return "erro interno; tente novamente"
	}
}

func ipDe(c net.Conn) string {
	host, _, err := net.SplitHostPort(c.RemoteAddr().String())
	if err != nil {
		return c.RemoteAddr().String()
	}
	return host
}

// acaoJogo encaminha os pedidos de jogo ao mundo. O mundo confere tudo
// (alcance, recarga, mana, itens) e devolve o erro para mostrar ao jogador.
func (s *Servidor) acaoJogo(id int64, p Pedido) (any, string) {
	m := s.mundo
	switch p.Tipo {
	case "atacar":
		return nil, m.Atacar(id, p.Alvo)
	case "usar_skill":
		return nil, m.UsarSkill(id, p.Skill, p.Alvo)
	case "melhorar_skill":
		return nil, m.MelhorarSkill(id, p.Skill)
	case "usar_item":
		return nil, m.UsarItem(id, p.Slot)
	case "equipar":
		return nil, m.Equipar(id, p.Slot)
	case "desequipar":
		return nil, m.Desequipar(id, p.Equip)
	case "descartar":
		return nil, m.Descartar(id, p.Slot)
	case "falar_npc":
		return m.FalarNPC(id, p.NPC)
	case "aceitar_missao":
		return nil, m.AceitarMissao(id, p.Missao, p.NPC)
	case "entregar_missao":
		return nil, m.EntregarMissao(id, p.Missao, p.NPC)
	case "abandonar_missao":
		return nil, m.AbandonarMissao(id, p.Missao)
	case "comprar":
		return nil, m.Comprar(id, p.NPC, p.Item, p.Qtd)
	case "reparar":
		return nil, m.Reparar(id, p.NPC)
	case "renascer":
		return nil, m.Renascer(id)
	case "grupo_convidar":
		return nil, m.ConvidarGrupo(id, p.Nome)
	case "grupo_aceitar":
		return nil, m.AceitarGrupo(id)
	case "grupo_sair":
		return nil, m.SairGrupo(id)
	case "ficha":
		return nil, m.PedirFicha(id)
	}
	return nil, "tipo de mensagem desconhecido"
}
