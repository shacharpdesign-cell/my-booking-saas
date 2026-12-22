import type { Metadata } from "next";
import type { ReactNode } from "react";
import { Geist, Geist_Mono } from "next/font/google";
import "./globals.css";
import Accessibility from "./ui/Accessibility";
import PublicFooter from "./ui/PublicFooter";
import PwaRegister from "./ui/PwaRegister";

const geistSans = Geist({
  variable: "--font-geist-sans",
  subsets: ["latin"],
});

const geistMono = Geist_Mono({
  variable: "--font-geist-mono",
  subsets: ["latin"],
});

export const metadata: Metadata = {
  title: "MyBooking | ניהול והזמנת תורים",
  description: "MyBooking — מערכת לניהול העסק והזמנת תורים אונליין.",
  manifest: "/manifest.webmanifest",
  icons: {
    icon: "/mybooking-icon.svg",
    apple: "/mybooking-icon.svg",
  },
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html
      lang="he"
      dir="rtl"
      className={`${geistSans.variable} ${geistMono.variable} h-full antialiased`}
    >
      <body className="min-h-full flex flex-col">
        <a href="#main-content" className="skip-link">דילוג לתוכן הראשי</a>
        {children}
        <PublicFooter />
        <PwaRegister />
        <Accessibility />
      </body>
    </html>
  );
}
