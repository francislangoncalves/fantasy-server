// Pacote mundo é o coração do servidor autoritativo: guarda onde cada
// jogador está e move todos 20 vezes por segundo.
//
// O cliente NUNCA diz "estou na posição X". Ele só diz "quero andar para
// frente-direita" (uma intenção). O servidor aplica a velocidade da regra,
// confere colisão com casas e bordas do mapa, e conta a todos o resultado.
// Por isso "speed hack" e "atravessar parede" não funcionam aqui.
package mundo

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"sync"
	"time"
)

const (
	TicksPorSegundo = 20
	Velocidade      = 5.0 // metros por segundo, igual para todos por enquanto
	// Se o cliente parar de mandar intenções por este tempo, o personagem
	// para (evita "andar sozinho" quando a conexão engasga).
	expiracaoIntencao = 1500 * time.Millisecond
)

var ErrJaNoMundo = errors.New("este personagem já está no jogo")

type Jogador struct {
	ID     int64
	Nome   string
	Classe string
	X, Z   float64
	Rot    float64 // para onde está virado (radianos)

	dx, dz      float64 // intenção atual (vetor de no máximo 1)
	ultimoInput time.Time
	enviar      func([]byte) bool
}

// VistaJogador é o que os outros enxergam de um jogador.
type VistaJogador struct {
	ID     int64   `json:"id"`
	Nome   string  `json:"nome"`
	Classe string  `json:"classe"`
	X      float64 `json:"x"`
	Z      float64 `json:"z"`
	Rot    float64 `json:"r"`
}

type Mundo struct {
	Mapa      *Mapa
	mu        sync.Mutex
	jogadores map[int64]*Jogador
	tick      uint64
}

func Novo(m *Mapa) *Mundo {
	return &Mundo{Mapa: m, jogadores: make(map[int64]*Jogador)}
}

// Entrar coloca um personagem no mundo. enviar é usado para mandar a ele
// as atualizações; se devolver false, a conexão está lenta/caída.
func (m *Mundo) Entrar(id int64, nome, classe string, x, z float64, enviar func([]byte) bool) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, existe := m.jogadores[id]; existe {
		return ErrJaNoMundo
	}
	if !m.Mapa.livre(x, z) {
		x, z = 0, 0 // posição salva inválida: volta para o centro
	}
	m.jogadores[id] = &Jogador{ID: id, Nome: nome, Classe: classe, X: x, Z: z, enviar: enviar}
	return nil
}

// Sair tira o personagem do mundo e devolve a última posição (para salvar).
func (m *Mundo) Sair(id int64) (x, z float64, ok bool) {
	m.mu.Lock()
	defer m.mu.Unlock()
	j, ok := m.jogadores[id]
	if !ok {
		return 0, 0, false
	}
	delete(m.jogadores, id)
	return j.X, j.Z, true
}

// DefinirIntencao registra para onde o jogador QUER andar.
// Devolve false se os números forem absurdos (sinal de cliente adulterado).
func (m *Mundo) DefinirIntencao(id int64, dx, dz float64) bool {
	if math.IsNaN(dx) || math.IsNaN(dz) || math.IsInf(dx, 0) || math.IsInf(dz, 0) {
		return false
	}
	tam := math.Hypot(dx, dz)
	if tam > 1.0001 {
		if tam > 1.5 {
			return false // ninguém aperta "mais que tudo" para frente
		}
		dx, dz = dx/tam, dz/tam
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if j, ok := m.jogadores[id]; ok {
		j.dx, j.dz = dx, dz
		j.ultimoInput = time.Now()
	}
	return true
}

// Rodar é o "relógio" do mundo. Fica rodando até o servidor desligar.
func (m *Mundo) Rodar(ctx context.Context) {
	t := time.NewTicker(time.Second / TicksPorSegundo)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			m.passo(1.0 / TicksPorSegundo)
		}
	}
}

func (m *Mundo) passo(dt float64) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.tick++
	agora := time.Now()
	vistas := make([]VistaJogador, 0, len(m.jogadores))
	for _, j := range m.jogadores {
		if agora.Sub(j.ultimoInput) > expiracaoIntencao {
			j.dx, j.dz = 0, 0
		}
		if j.dx != 0 || j.dz != 0 {
			nx := j.X + j.dx*Velocidade*dt
			nz := j.Z + j.dz*Velocidade*dt
			// Tenta mover nos dois eixos; se bater, tenta deslizar em um só.
			switch {
			case m.Mapa.livre(nx, nz):
				j.X, j.Z = nx, nz
			case m.Mapa.livre(nx, j.Z):
				j.X = nx
			case m.Mapa.livre(j.X, nz):
				j.Z = nz
			}
			j.Rot = math.Atan2(j.dx, j.dz)
		}
		vistas = append(vistas, VistaJogador{ID: j.ID, Nome: j.Nome, Classe: j.Classe,
			X: arred(j.X), Z: arred(j.Z), Rot: arred(j.Rot)})
	}
	if len(vistas) == 0 {
		return
	}
	msg, _ := json.Marshal(map[string]any{"tipo": "estado", "tick": m.tick, "jogadores": vistas})
	msg = append(msg, '\n')
	for _, j := range m.jogadores {
		j.enviar(msg) // se a fila do jogador estiver cheia, ele perde este quadro
	}
}

func arred(v float64) float64 { return math.Round(v*100) / 100 }
