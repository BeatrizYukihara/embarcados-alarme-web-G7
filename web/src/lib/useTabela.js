import { useEffect, useState } from 'react';
import { supabase } from './supabase.js';

/**
 * Lê uma tabela e mantém atualizada via Supabase Realtime.
 * chave: coluna primária usada para mesclar as mudanças.
 */
export function useTabela(tabela, chave, { ordem, limite } = {}) {
  const [linhas, setLinhas] = useState([]);
  const [erro, setErro] = useState(null);

  useEffect(() => {
    let ativo = true;
    let q = supabase.from(tabela).select('*');
    if (ordem) q = q.order(ordem, { ascending: false });
    if (limite) q = q.limit(limite);
    q.then(({ data, error }) => {
      if (!ativo) return;
      if (error) setErro(error.message);
      else setLinhas(data);
    });

    const canal = supabase
      .channel(`rt-${tabela}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: tabela }, (p) => {
        setLinhas((atual) => {
          if (p.eventType === 'DELETE') return atual.filter((l) => l[chave] !== p.old[chave]);
          const resto = atual.filter((l) => l[chave] !== p.new[chave]);
          const novo = [p.new, ...resto];
          if (ordem) novo.sort((a, b) => String(b[ordem]).localeCompare(String(a[ordem])));
          return limite ? novo.slice(0, limite) : novo;
        });
      })
      .subscribe();

    return () => { ativo = false; supabase.removeChannel(canal); };
  }, [tabela, chave, ordem, limite]);

  return { linhas, erro };
}
