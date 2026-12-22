export const MAX_MUTATION_JSON_BYTES = 16 * 1024;

export function hasOversizedContentLength(request, limit = MAX_MUTATION_JSON_BYTES) {
  const value = request.headers.get('content-length');
  if (!value) return false;
  if (!/^\d+$/.test(value)) return true;
  return Number(value) > limit;
}

export async function readMutationJson(request, limit = MAX_MUTATION_JSON_BYTES) {
  if (hasOversizedContentLength(request, limit)) return { error: 'payload-too-large' };
  let text;
  try {
    text = await request.text();
  } catch {
    return { error: 'invalid-json' };
  }
  if (Buffer.byteLength(text, 'utf8') > limit) return { error: 'payload-too-large' };
  try {
    return { body: JSON.parse(text) };
  } catch {
    return { error: 'invalid-json' };
  }
}
