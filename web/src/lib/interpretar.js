// Traduz os estados técnicos das MEFs para frases que qualquer pessoa entende.
// O nome técnico continua visível em letra menor (útil na arguição).

export const SENSORES = {
  1: 'PIR + ultrassom',
  2: 'barreira óptica + força',
  3: 'reed + capacitivo',
  4: 'vibração + microfone',
};

// tom: ok | info | atencao | perigo | neutro
export function interpretarZona(z, central) {
  if (z.isolada) return { tom: 'neutro', icone: '⏸', titulo: 'Isolada', detalhe: 'Fora da proteção (cobertura reduzida)' };
  if (z.al && z.deg) return { tom: 'perigo', icone: '⚠', titulo: 'Intrusão não confirmada', detalhe: 'Só um sensor detectou; cobertura degradada' };
  if (z.al && z.estado === 'CONFIRMA') return { tom: 'atencao', icone: '◔', titulo: 'Detecção, aguardando 2º sensor', detalhe: 'Primeira evidência; confirmando dentro de Tcorr' };
  if (z.al) return { tom: 'perigo', icone: '●', titulo: 'Intrusão confirmada', detalhe: 'Os dois sensores detectaram' };
  if (z.manutencao) return { tom: 'atencao', icone: '🔧', titulo: 'Precisa de manutenção', detalhe: 'Falha de sensor ou teste pendente' };
  if (z.deg) return { tom: 'atencao', icone: '!', titulo: 'Cobertura degradada', detalhe: 'Um dos sensores não está respondendo' };
  if (z.teste) return { tom: 'info', icone: '⚙', titulo: 'Em modo teste', detalhe: 'Injeção de falhas ativa' };
  const armada = ['ARMADA', 'ATRASO', 'DISPARO'].includes(central?.estado);
  return armada
    ? { tom: 'ok', icone: '✓', titulo: 'Vigiando', detalhe: 'Sensores ok' }
    : { tom: 'ok', icone: '✓', titulo: 'Pronta', detalhe: 'Sensores ok, central desarmada' };
}

export function interpretarCentral(central, zonas) {
  const e = central?.estado;
  const violadas = zonas.filter((z) => z.al).map((z) => z.zona);
  const lista = violadas.length ? `zona${violadas.length > 1 ? 's' : ''} ${violadas.join(', ')}` : '';
  switch (e) {
    case 'DISPARO':
      return { tom: 'perigo', titulo: 'Alarme disparado', detalhe: `Sirene ativa${lista ? ` · ${lista}` : ''}` };
    case 'ATRASO':
      return { tom: 'atencao', titulo: 'Intrusão detectada', detalhe: `Sirene em ${central.atraso_s ?? '?'} s se não desarmar${lista ? ` · ${lista}` : ''}` };
    case 'ARMADA':
    case 'ARMANDO':
      return { tom: 'ok', titulo: e === 'ARMANDO' ? 'Armando…' : 'Casa protegida', detalhe: 'Central armada' };
    case 'DESARMADA':
      return { tom: 'neutro', titulo: 'Desarmada', detalhe: 'A casa não está sendo vigiada' };
    default:
      return { tom: 'neutro', titulo: 'Sem informação', detalhe: 'Aguardando dados da central' };
  }
}

export function resumoZonas(zonas) {
  const isoladas = zonas.filter((z) => z.isolada).length;
  const problema = zonas.filter((z) => !z.isolada && (z.deg || z.manutencao)).length;
  const partes = [`${zonas.length - isoladas} de ${zonas.length} zonas ativas`];
  if (isoladas) partes.push(`${isoladas} isolada${isoladas > 1 ? 's' : ''}`);
  if (problema) partes.push(`${problema} com problema`);
  return partes.join(' · ');
}
