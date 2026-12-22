function csvEscape(value) {
  const text = value == null ? '' : String(value);
  return /[",\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text;
}

export function summarizeAppointments(appointments = []) {
  const scheduled = appointments.filter((item) => item.status === 'scheduled').length;
  const completed = appointments.filter((item) => item.status === 'completed').length;
  const cancelled = appointments.filter((item) => item.status === 'cancelled').length;
  const noShow = appointments.filter((item) => ['no_show','noshow'].includes(item.status)).length;
  const expectedValue = appointments.reduce((sum, item) => sum + (Number.isFinite(item.expectedValue) ? item.expectedValue : 0), 0);
  const recordedRevenue = appointments.reduce((sum, item) => sum + (item.paymentStatus === 'captured' ? (Number.isFinite(item.paidValue) ? item.paidValue : 0) : 0), 0);
  return { scheduled, completed, cancelled, noShow, cancellationRate: appointments.length ? cancelled / appointments.length : 0, occupancy: appointments.length ? (completed + scheduled) / appointments.length : 0, expectedValue, recordedRevenue };
}

export function createHebrewCsv(rows, columns) {
  const header = columns.map((column) => csvEscape(column.label)).join(',');
  const body = rows.map((row) => columns.map((column) => csvEscape(row[column.key])).join(',')).join('\n');
  return `\uFEFF${header}\n${body}`;
}
