// arvorezinha da tela de login
export default function Arvore() {
  return (
    <svg className="arvore" width="64" height="76" viewBox="0 0 64 76" aria-hidden>
      <rect x="28" y="62" width="8" height="10" rx="1.5" fill="#6b5232" />
      <path d="M32 14 52 40H42L58 62H6L22 40H12Z" fill="var(--primario)" />
      <path d="M17 40c8 4 20 4 30-2M11 58c12 5 30 5 42-3" fill="none" stroke="var(--ouro)" strokeWidth="1.6" strokeLinecap="round" />
      <circle cx="26" cy="47" r="2.6" fill="var(--ouro)" /><circle cx="40" cy="31" r="2.3" fill="#e9e3d4" />
      <circle cx="44" cy="52" r="2.6" fill="#a3242d" /><circle cx="20" cy="56" r="2.3" fill="#e9e3d4" /><circle cx="33" cy="54" r="2" fill="var(--ouro)" />
      <path d="M32 2l2.4 5.6 6 .5-4.6 4 1.4 5.9L32 15l-5.2 3 1.4-5.9-4.6-4 6-.5z" fill="var(--ouro)" />
    </svg>
  );
}
