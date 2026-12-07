import { useEffect, useState } from 'react';

// sistema -> claro -> escuro -> sistema
const ORDEM = ['sistema', 'claro', 'escuro'];
const CHAVE = 'g7-tema';

function aplicar(tema) {
  const raiz = document.documentElement;
  if (tema === 'sistema') raiz.removeAttribute('data-tema');
  else raiz.setAttribute('data-tema', tema);
  const escuro = tema === 'escuro' || (tema === 'sistema' && matchMedia('(prefers-color-scheme: dark)').matches);
  document.querySelector('meta[name=theme-color]')?.setAttribute('content', escuro ? '#0b1411' : '#f6f3ec');
}

export function useTema() {
  const [tema, setTema] = useState(() => localStorage.getItem(CHAVE) || 'sistema');
  useEffect(() => {
    aplicar(tema);
    if (tema === 'sistema') localStorage.removeItem(CHAVE);
    else localStorage.setItem(CHAVE, tema);
  }, [tema]);
  const proximo = () => setTema((t) => ORDEM[(ORDEM.indexOf(t) + 1) % ORDEM.length]);
  return { tema, proximo };
}
