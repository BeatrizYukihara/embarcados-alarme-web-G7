// estrela de oito pontas usada na marca
export default function Estrela({ tamanho = 18 }) {
  return (
    <svg className="estrela" width={tamanho} height={tamanho} viewBox="0 0 24 24" aria-hidden>
      <path d="M12 1.5l1.9 6.6 6.6-1.9-4.7 5 4.7 5-6.6-1.9L12 20.9l-1.9-6.6-6.6 1.9 4.7-5-4.7-5 6.6 1.9z" fill="currentColor" />
      <circle cx="12" cy="11.2" r="1.6" fill="var(--superficie)" />
    </svg>
  );
}
