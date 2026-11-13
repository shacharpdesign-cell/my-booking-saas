import Link from 'next/link';
import type { ReactNode } from 'react';

export default function PolicyPage({ children }: { children: ReactNode }) {
  return <main id="main-content" tabIndex={-1} className="statement" dir="rtl">
    <Link href="/" className="policy-brand" aria-label="MyBooking — עמוד הבית"><span dir="ltr">MyBooking</span></Link>
    <article>{children}</article>
  </main>;
}
