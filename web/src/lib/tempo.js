import { useEffect, useState } from 'react';

// Limite para considerar um dado "recente". Acima disso o painel avisa "dado antigo".
export const LIMITE_RECENTE_S = 60;

export function useAgora(intervaloMs = 1000) {
  const [agora, setAgora] = useState(Date.now());
  useEffect(() => {
    const id = setInterval(() => setAgora(Date.now()), intervaloMs);
    return () => clearInterval(id);
  }, [intervaloMs]);
  return agora;
}

export function idadeS(iso, agora = Date.now()) {
  if (!iso) return Infinity;
  return Math.max(0, Math.round((agora - new Date(iso).getTime()) / 1000));
}

export function textoIdade(s) {
  if (!Number.isFinite(s)) return 'nunca';
  if (s < 60) return `há ${s} s`;
  if (s < 3600) return `há ${Math.floor(s / 60)} min`;
  if (s < 86400) return `há ${Math.floor(s / 3600)} h`;
  return `há ${Math.floor(s / 86400)} d`;
}

export function dataHora(iso) {
  return iso ? new Date(iso).toLocaleString('pt-BR') : '-';
}
