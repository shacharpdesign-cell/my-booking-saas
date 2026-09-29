import { Pool } from 'pg';

const globalForBookingDatabase = globalThis;

export function getBookingDatabase() {
  const connectionString = process.env.BOOKING_DATABASE_URL;
  if (!connectionString) throw new Error('Booking database is not configured.');

  if (!globalForBookingDatabase.bookingDatabasePool) {
    globalForBookingDatabase.bookingDatabasePool = new Pool({
      connectionString,
      ssl: { rejectUnauthorized: true },
      max: 4,
      connectionTimeoutMillis: 5000,
      idleTimeoutMillis: 10000,
    });
  }
  return globalForBookingDatabase.bookingDatabasePool;
}