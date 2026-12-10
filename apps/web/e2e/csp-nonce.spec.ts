import { expect, test } from '@playwright/test';

// docs/04-security.md section 5: a script runs only when it carries the nonce of this very response. A page that Next.js
// prerendered at build time has no nonce on its script tags, and the browser then blocks every one of them. That only
// happens in a production build, so this must also run against `next build && next start`.

/** Any value passes the proxy's cheap cookie gate; only the HTML of the page is looked at. */
const SIGNED_IN = { cookie: '__Host-vos_session=probe' };

const PAGES = [
  '/login',
  '/signup',
  '/forgot-password',
  '/verify-email',
  '/reset-password',
  '/accept-invite',
  '/select-workspace',
  '/',
  '/calendar',
  '/bookings',
  '/bookings/unknown',
  '/setup',
  '/settings',
  '/no-such-page',
];

for (const path of PAGES) {
  test(`every script of ${path} carries the response's CSP nonce`, async ({ request }) => {
    const response = await request.get(path, { headers: SIGNED_IN, maxRedirects: 0 });
    const scriptSrc = (response.headers()['content-security-policy'] ?? '')
      .split(';')
      .map((directive) => directive.trim())
      .find((directive) => directive.startsWith('script-src '));
    const nonce = /'nonce-([^']+)'/.exec(scriptSrc ?? '')?.[1];
    expect(nonce, 'the policy names a nonce').toBeTruthy();
    expect(scriptSrc).not.toContain("'unsafe-inline'");

    const scripts = (await response.text()).match(/<script\b[^>]*>/g) ?? [];
    expect(scripts.length).toBeGreaterThan(0);
    expect(scripts.filter((tag) => !tag.includes(`nonce="${nonce}"`))).toEqual([]);
  });
}
