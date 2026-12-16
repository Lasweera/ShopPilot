/**
 * Refuses to start a production server with settings that would make it unsafe or unable to
 * do its job, and says plainly what to fix. Does nothing in development or tests.
 */
export function checkProductionConfig(env: NodeJS.ProcessEnv = process.env) {
  if (env.NODE_ENV !== 'production') return;
  const problems: string[] = [];
  const warnings: string[] = [];
  const weak = (v?: string) => !v || v.length < 32 || /change-this|secret|password/i.test(v);

  if (!env.DATABASE_URL) problems.push('DATABASE_URL is not set.');
  if (weak(env.JWT_SECRET)) problems.push('JWT_SECRET must be a random string of at least 32 characters (not an example value).');
  if (weak(env.ADMIN_JWT_SECRET)) problems.push('ADMIN_JWT_SECRET must be set to a different random string of at least 32 characters, so an admin sign-in can never be a shop sign-in.');
  else if (env.ADMIN_JWT_SECRET === env.JWT_SECRET) problems.push('ADMIN_JWT_SECRET must differ from JWT_SECRET.');
  if (!env.LICENSE_PRIVATE_KEY) problems.push('LICENSE_PRIVATE_KEY is not set. Make one with: node scripts/admin.js make-keys');

  if (env.LICENSE_ENFORCEMENT !== 'on') warnings.push('LICENSE_ENFORCEMENT is not "on": shops can work without a licence.');
  if (env.LICENSE_ENFORCEMENT === 'on' && !(env.BANK_NAME && env.BANK_ACCOUNT_NAME && env.BANK_ACCOUNT_NUMBER)) {
    problems.push('Licences are enforced but BANK_NAME, BANK_ACCOUNT_NAME and BANK_ACCOUNT_NUMBER are not set, so customers cannot see where to pay.');
  }
  if (!(env.SMTP_HOST && env.SMTP_PORT && env.SMTP_USER && env.SMTP_PASS)) {
    warnings.push('Email is not set up (SMTP_*): nobody can check their address or reset a password, and payment emails are not sent.');
  }
  if (!env.CORS_ORIGINS) warnings.push('CORS_ORIGINS is empty: browsers on other addresses are refused (fine unless you run the web app).');

  for (const w of warnings) console.warn(`[config] ${w}`);
  if (problems.length) {
    throw new Error(`The server cannot start in production:\n - ${problems.join('\n - ')}`);
  }
}
