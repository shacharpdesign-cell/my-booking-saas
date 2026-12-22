import './globals.css';

export const metadata = {
  title: 'MyBooking | הדגמת מערכת עסקית',
  description: 'דוגמה אינטראקטיבית למערכת ניהול תורים, לקוחות וקיבולת שיעורים.',
};

export default function RootLayout({ children }) {
  return (
    <html lang="he" dir="rtl">
      <body className="min-h-full antialiased">{children}</body>
    </html>
  );
}
