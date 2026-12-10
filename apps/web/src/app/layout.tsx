import type { Metadata, Viewport } from 'next';
import type { ReactNode } from 'react';
import { connection } from 'next/server';
import { NextIntlClientProvider } from 'next-intl';
import { getLocale, getTranslations } from 'next-intl/server';
import { Toaster } from '@/components/ui/sonner';
import { directionOf, type Locale } from '@/i18n/config';
import { QueryProvider } from '@/lib/api/query-provider';
import { latinFont } from './fonts';
import './globals.css';

export async function generateMetadata(): Promise<Metadata> {
  const t = await getTranslations('Meta');
  return {
    title: { default: t('title'), template: `%s · ${t('title')}` },
    description: t('description'),
  };
}

export const viewport: Viewport = { width: 'device-width', initialScale: 1 };

export default async function RootLayout({ children }: { children: ReactNode }) {
  // Every page is rendered per request. The CSP nonce (src/proxy.ts) is new for each response, and Next.js can only put
  // it on the script tags while it renders for that request: a page prerendered at build time has none, and the browser
  // blocks all of its scripts. Do not remove this without another way to allow those scripts.
  await connection();
  const locale = (await getLocale()) as Locale;
  const dir = directionOf(locale);

  return (
    <html lang={locale} dir={dir} className={latinFont.variable}>
      <body className="bg-background text-foreground min-h-dvh antialiased">
        <NextIntlClientProvider>
          <QueryProvider>
            {children}
            <Toaster dir={dir} position="top-center" richColors closeButton />
          </QueryProvider>
        </NextIntlClientProvider>
      </body>
    </html>
  );
}
