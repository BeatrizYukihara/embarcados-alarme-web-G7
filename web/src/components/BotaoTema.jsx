import { useTema } from '../lib/tema.js';

const NOME = { sistema: 'Tema do sistema', claro: 'Tema claro', escuro: 'Tema escuro' };

export default function BotaoTema() {
  const { tema, proximo } = useTema();
  return (
    <button className="botao-tema" type="button" onClick={proximo} title={`${NOME[tema]} (toque para trocar)`} aria-label={NOME[tema]}>
      <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden>
        {tema === 'claro' && (<><circle cx="12" cy="12" r="4.5" /><path d="M12 2v2.5M12 19.5V22M2 12h2.5M19.5 12H22M4.9 4.9l1.8 1.8M17.3 17.3l1.8 1.8M4.9 19.1l1.8-1.8M17.3 6.7l1.8-1.8" /></>)}
        {tema === 'escuro' && <path d="M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z" />}
        {tema === 'sistema' && (<><circle cx="12" cy="12" r="8.5" /><path d="M12 3.5v17A8.5 8.5 0 0 0 12 3.5z" fill="currentColor" /></>)}
      </svg>
    </button>
  );
}
