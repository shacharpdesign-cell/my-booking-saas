import Link from 'next/link';

export default function PolicyLinks({ onNavigate }: { onNavigate?: () => void }) {
  return <nav aria-label="מידע משפטי ונגישות" className="policy-links">
    <Link href="/privacy" onClick={onNavigate}>מדיניות פרטיות</Link>
    <span aria-hidden="true">|</span>
    <Link href="/terms" onClick={onNavigate}>תנאי שימוש</Link>
    <span aria-hidden="true">|</span>
    <Link href="/accessibility" onClick={onNavigate}>הצהרת נגישות</Link>
  </nav>;
}
