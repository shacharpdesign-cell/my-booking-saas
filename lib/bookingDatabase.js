import { Pool } from 'pg';

const globalForBookingDatabase = globalThis;
const verifiedClients = new WeakSet();

function getPool() {
  const connectionString = process.env.BOOKING_DATABASE_URL;
  if (!connectionString) throw new Error('Booking database is not configured.');
  let parsed;
  try {
    parsed = new URL(connectionString);
  } catch {
    throw new Error('Booking database connection is invalid.');
  }
  const username = decodeURIComponent(parsed.username);
  const caBase64 = process.env.BOOKING_DATABASE_CA;
  const ca = caBase64 ? Buffer.from(caBase64, 'base64').toString('utf8') : '';
  if (!['postgres:', 'postgresql:'].includes(parsed.protocol)
      || !/^booking_api(?:[._][a-z0-9-]+)?$/i.test(username)
      || parsed.searchParams.get('sslmode') !== 'verify-full'
      || !ca.includes('-----BEGIN CERTIFICATE-----')
      || !ca.includes('-----END CERTIFICATE-----')) {
    throw new Error('Booking database must use the restricted booking_api role over TLS.');
  }

  if (!globalForBookingDatabase.bookingDatabasePool) {
    const poolUrl = new URL(connectionString);
    poolUrl.searchParams.delete('sslmode');
    globalForBookingDatabase.bookingDatabasePool = new Pool({
      connectionString: poolUrl.toString(),
      ssl: { ca, rejectUnauthorized: true },
      max: 4,
      connectionTimeoutMillis: 5000,
      idleTimeoutMillis: 10000,
    });
  }
  return globalForBookingDatabase.bookingDatabasePool;
}

export async function queryBookingDatabase(sql, parameters = []) {
  const client = await getPool().connect();
  try {
    if (!verifiedClients.has(client)) {
      const identity = await client.query(
        'SELECT current_user',
      );
      const socket = client.connection?.stream;
      if (identity.rows[0]?.current_user !== 'booking_api'
          || socket?.encrypted !== true
          || socket?.authorized !== true) {
        throw new Error('Booking database connection failed role/TLS verification.');
      }
      verifiedClients.add(client);
    }
    return await client.query(sql, parameters);
  } finally {
    client.release();
  }
}