import jwt, { type SignOptions } from 'jsonwebtoken';
import type { User } from '@prisma/client';

const developmentSecret = 'karipa-shared-local-development-only';
const refreshGraceSeconds = 7 * 24 * 60 * 60;
export type SessionUser = Pick<User, 'id' | 'email' | 'name' | 'sessionVersion' | 'isVerified'>;

function jwtSecret(): string {
  const secret = process.env.JWT_SECRET;
  if (!secret || (process.env.NODE_ENV === 'production' && secret === developmentSecret)) {
    throw new Error('Configure a JWT_SECRET appropriate for this environment');
  }
  return secret;
}

export function validateSessionConfig() {
  const secret = jwtSecret();
  if (process.env.NODE_ENV === 'production') return;
  const configured = secret === developmentSecret ? 'the shared local default' : 'a custom secret';
  console.info(`Karipa development JWT_SECRET uses ${configured}. Teammate backends with a different JWT_SECRET will reject these sessions. See backend/.env.example.`);
}

export function signSession(user: SessionUser) {
  const { email, name, sessionVersion } = user;
  const expiresIn = (process.env.JWT_EXPIRES_IN || '30d') as SignOptions['expiresIn'];
  return jwt.sign({ email, name, sessionVersion }, jwtSecret(), {
    subject: user.id.toString(),
    expiresIn,
  });
}

export function readSession(token: string, refresh: boolean) {
  const payload = jwt.verify(token, jwtSecret(), {
    algorithms: ['HS256'],
    ignoreExpiration: refresh,
  });
  if (typeof payload !== 'object' || !payload.sub || !/^[1-9]\d{0,18}$/.test(payload.sub) ||
      (refresh && (typeof payload.exp !== 'number' ||
        Date.now() >= (payload.exp + refreshGraceSeconds) * 1000))) {
    throw new Error('Invalid session claims');
  }

  const id = BigInt(payload.sub);
  const sessionVersion = payload.sessionVersion ?? 0;
  if (id > 9223372036854775807n || !Number.isSafeInteger(sessionVersion) || sessionVersion < 0) {
    throw new Error('Invalid session claims');
  }
  const email = typeof payload.email === 'string' ? payload.email : undefined;
  const name = typeof payload.name === 'string' ? payload.name : undefined;
  return { id, email, name, sessionVersion };
}
