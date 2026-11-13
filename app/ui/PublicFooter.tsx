'use client';

import { usePathname } from 'next/navigation';
import PolicyLinks from './PolicyLinks';

export default function PublicFooter() {
  const pathname = usePathname();
  if (pathname === '/panel' || pathname.startsWith('/panel/')) return null;
  return <footer className="public-footer" dir="rtl">
    <p className="font-semibold" dir="ltr">MyBooking</p>
    <PolicyLinks />
    <p dir="ltr">© MyBooking</p>
  </footer>;
}
