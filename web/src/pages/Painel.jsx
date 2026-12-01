import { useTabela } from '../lib/useTabela.js';
import { useAgora, dataHora } from '../lib/tempo.js';
import ZonaCard from '../components/ZonaCard.jsx';
import Conexao from '../components/Conexao.jsx';
import Comando from '../components/Comando.jsx';
import Idade from '../components/Idade.jsx';

export default function Painel() {
  const agora = useAgora();
  const { linhas: estado, erro } = useTabela('estado_atual', 'zona');
  const { linhas: conexoes } = useTabela('conexao', 'dispositivo');
  const { linhas: comandos } = useTabela('comandos', 'cmd_id', { ordem: 'emitido_em', limite: 20 });

  if (erro) return <p className="erro">Erro ao ler o estado: {erro}</p>;

  const central = estado.find((l) => l.zona === 0);
  const zonas = estado.filter((l) => l.zona > 0).sort((a, b) => a.zona - b.zona);

  return (
    <>
      <Conexao c={conexoes[0]} agora={agora} />

      <div className={`cartao central ${central?.estado?.toLowerCase() ?? ''}`}>
        <div className="linha">
          <span>Central</span>
          <span className="display">{central?.display ?? '-'}</span>
        </div>
        <div className="estado-central">{central?.estado ?? 'DESCONHECIDO'}</div>
        <small>
          Atraso: {central?.atraso_s ?? '-'} s{central?.sirene ? ' · SIRENE ATIVA' : ''} ·{' '}
          <Idade iso={central?.atualizado_em} agora={agora} />
        </small>
        <small>Horário no dispositivo: {dataHora(central?.ts_dispositivo)}</small>
      </div>

      <Comando central={central} ultimo={comandos.find((c) => c.zona == null)} />

      <div className="grade-zonas">
        {zonas.map((z) => (
          <ZonaCard key={z.zona} z={z} agora={agora} central={central}
            ultimo={comandos.find((c) => c.zona === z.zona)} />
        ))}
      </div>
    </>
  );
}
