# Rede: cuida da conexão com o servidor (TCP + TLS) e troca de mensagens.
# Fica sempre carregado (autoload), então qualquer tela pode usar Rede.enviar().
#
# O cliente só manda PEDIDOS e INTENÇÕES ("quero andar para a direita").
# Quem decide o que acontece é sempre o servidor.
extends Node

signal conectado
signal desconectado(motivo: String)
signal mensagem(dados: Dictionary)

const TEMPO_LIMITE_CONEXAO := 6.0

# Caminho do certificado do servidor. Por padrão: "servidor.crt" ao lado do .exe.
var caminho_cert := ""

var _tcp: StreamPeerTCP
var _tls: StreamPeerTLS
var _opcoes: TLSOptions
var _buffer := PackedByteArray()
var _seq := 0
var _pronto := false
var _tempo := 0.0


func caminho_certificado() -> String:
	if caminho_cert != "":
		return caminho_cert
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://servidor.crt")
	return OS.get_executable_path().get_base_dir().path_join("servidor.crt")


# Começa a conectar. Devolve "" se começou bem, ou a mensagem de erro.
func conectar(host: String, porta: int) -> String:
	fechar()
	var cert := X509Certificate.new()
	var caminho := caminho_certificado()
	if not FileAccess.file_exists(caminho) or cert.load(caminho) != OK:
		return "Não achei o certificado do servidor em:\n" + caminho
	# Só confiamos no NOSSO certificado: ninguém consegue se passar pelo servidor.
	_opcoes = TLSOptions.client(cert, "localhost")
	_tcp = StreamPeerTCP.new()
	if _tcp.connect_to_host(host, porta) != OK:
		_tcp = null
		return "Endereço do servidor inválido."
	_tempo = 0.0
	return ""


func esta_pronto() -> bool:
	return _pronto


func enviar(dados: Dictionary) -> void:
	if not _pronto:
		return
	# "seq" sempre aumenta: o servidor recusa mensagens repetidas (replay).
	_seq += 1
	dados["seq"] = _seq
	_tls.put_data((JSON.stringify(dados) + "\n").to_utf8_buffer())


func fechar() -> void:
	if _tls:
		_tls.disconnect_from_stream()
	elif _tcp:
		_tcp.disconnect_from_host()
	_tls = null
	_tcp = null
	_pronto = false
	_buffer.clear()
	_seq = 0


func _falhar(motivo: String) -> void:
	fechar()
	desconectado.emit(motivo)


func _process(delta: float) -> void:
	if _tcp == null:
		return
	if not _pronto:
		_tempo += delta
		if _tempo > TEMPO_LIMITE_CONEXAO:
			_falhar("O servidor não respondeu. Ele está ligado?")
			return
	if _tls == null:
		_tcp.poll()
		match _tcp.get_status():
			StreamPeerTCP.STATUS_CONNECTED:
				_tls = StreamPeerTLS.new()
				if _tls.connect_to_stream(_tcp, "localhost", _opcoes) != OK:
					_falhar("Falha ao iniciar a conexão segura (TLS).")
			StreamPeerTCP.STATUS_ERROR, StreamPeerTCP.STATUS_NONE:
				_falhar("Não consegui conectar ao servidor. Ele está ligado?")
		return
	_tls.poll()
	match _tls.get_status():
		StreamPeerTLS.STATUS_HANDSHAKING:
			return
		StreamPeerTLS.STATUS_CONNECTED:
			if not _pronto:
				_pronto = true
				conectado.emit()
			_ler()
		StreamPeerTLS.STATUS_ERROR_HOSTNAME_MISMATCH, StreamPeerTLS.STATUS_ERROR:
			_falhar("Conexão segura recusada: o certificado não confere com o do servidor.")
		_:
			_falhar("A conexão com o servidor foi encerrada.")


func _ler() -> void:
	while _tls and _tls.get_available_bytes() > 0:
		var r: Array = _tls.get_data(_tls.get_available_bytes())
		if r[0] != OK:
			break
		_buffer.append_array(r[1])
	var fim := _buffer.find(10)  # 10 = fim de linha
	while fim >= 0:
		var linha := _buffer.slice(0, fim).get_string_from_utf8()
		_buffer = _buffer.slice(fim + 1)
		var dados = JSON.parse_string(linha)
		if dados is Dictionary:
			mensagem.emit(dados)
		if _tcp == null:
			return  # a mensagem fez a conexão fechar
		fim = _buffer.find(10)
