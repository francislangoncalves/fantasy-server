// Pacote limite implementa o "rate limit": cada IP ganha um balde de fichas.
// Cada ação gasta uma ficha e as fichas voltam aos poucos. Quem tenta rápido
// demais (robôs, ataques de força bruta) fica sem fichas e é recusado.
package limite

import (
	"sync"
	"time"
)

type balde struct {
	fichas float64
	visto  time.Time
}

type Limitador struct {
	mu         sync.Mutex
	baldes     map[string]*balde
	capacidade float64 // fichas máximas (rajada permitida)
	porSegundo float64 // velocidade de reposição
}

func Novo(capacidade int, porMinuto float64) *Limitador {
	l := &Limitador{
		baldes:     make(map[string]*balde),
		capacidade: float64(capacidade),
		porSegundo: porMinuto / 60,
	}
	go l.limparAntigos()
	return l
}

// Permitir gasta uma ficha da chave (ex: o IP). Devolve false se acabou.
func (l *Limitador) Permitir(chave string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	agora := time.Now()
	b, ok := l.baldes[chave]
	if !ok {
		b = &balde{fichas: l.capacidade, visto: agora}
		l.baldes[chave] = b
	}
	b.fichas += agora.Sub(b.visto).Seconds() * l.porSegundo
	if b.fichas > l.capacidade {
		b.fichas = l.capacidade
	}
	b.visto = agora
	if b.fichas < 1 {
		return false
	}
	b.fichas--
	return true
}

func (l *Limitador) limparAntigos() {
	for range time.Tick(time.Minute) {
		l.mu.Lock()
		for k, b := range l.baldes {
			if time.Since(b.visto) > 10*time.Minute {
				delete(l.baldes, k)
			}
		}
		l.mu.Unlock()
	}
}
