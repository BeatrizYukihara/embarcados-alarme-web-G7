import { useTabela } from '../lib/useTabela.js';
import { useAgora, idadeS } from '../lib/tempo.js';
import { interpretarCentral, resumoZonas } from '../lib/interpretar.js';
import ZonaCard from '../components/ZonaCard.jsx';
import Conexao from '../components/Conexao.jsx';
import Comando from '../components/Comando.jsx';
import Idade from '../components/Idade.jsx';

export default function Painel({ irPara }) {
  const agora = useAgora();
  const { linhas: estado, erro } = useTabela('estado_atual', 'zona');
  const { linhas: conexoes } = useTabela('conexao', 'dispositivo');
  const { linhas: comandos } = useTabela('comandos', 'cmd_id', { ordem: 'emitido_em', limite: 20 });

  if (erro) return <p className="msg erro">Erro ao ler o estado: {erro}</p>;

  const central = estado.find((l) => l.zona === 0);
  const zonas = estado.filter((l) => l.zona > 0).sort((a, b) => a.zona - b.zona);
  const info = interpretarCentral(central, zonas);
  // resultado de comando velho some depois de 5 min (pendente continua aparecendo)
  const ultimoCmd = comandos.find((c) => c.zona == null);
  const ultimo = ultimoCmd && (ultimoCmd.status === 'PENDENTE' || idadeS(ultimoCmd.emitido_em, agora) < 300) ? ultimoCmd : null;

  return (
    <>
      <Conexao c={conexoes[0]} agora={agora} />

      <section className={`heroi tom-${info.tom}`}>
        <div className="heroi-topo">
          <div>
            <h1>{info.titulo}</h1>
            <p>{info.detalhe}</p>
          </div>
          <span className="display" title="Display de 7 segmentos da central">{central?.display ?? '–'}</span>
        </div>
        <p className="heroi-resumo">{resumoZonas(zonas)} · atraso {central?.atraso_s ?? '–'} s</p>
        <Idade iso={central?.atualizado_em} agora={agora} />
        <Comando central={central} ultimo={ultimo} irPara={irPara} />
      </section>

      <h2 className="secao">Zonas <span className="fraco">toque para detalhes</span></h2>
      <ul className="zonas">
        {zonas.map((z) => (
          <ZonaCard key={z.zona} z={z} agora={agora} central={central}
            ultimo={comandos.find((c) => c.zona === z.zona)} />
        ))}
      </ul>

      <details className="legenda">
        <summary>O que significa cada cor?</summary>
        <ul>
          <li><span className="ponto ok" /> Verde: tudo certo</li>
          <li><span className="ponto atencao" /> Amarelo: atenção (detecção aguardando confirmação, falha ou manutenção)</li>
          <li><span className="ponto perigo" /> Vermelho: intrusão ou alarme</li>
          <li><span className="ponto neutro" /> Cinza: desarmada ou zona isolada</li>
          <li>Cartão apagado: a informação está desatualizada (mais de 1 min sem notícia)</li>
        </ul>
      </details>
    </>
  );
}
