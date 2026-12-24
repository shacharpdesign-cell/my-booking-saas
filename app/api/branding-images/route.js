import { createClient } from '@supabase/supabase-js';

export const runtime = 'nodejs';

function json(body, status = 200) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store' } });
}

function getServerClient() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const serviceRole = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !serviceRole) throw new Error('Branding storage is not configured.');
  return createClient(url, serviceRole, { auth: { persistSession: false } });
}

function webpDimensions(bytes) {
  if (bytes.length < 30 || bytes.toString('ascii', 0, 4) !== 'RIFF' || bytes.toString('ascii', 8, 12) !== 'WEBP') return null;
  if (bytes.toString('ascii', 12, 16) === 'VP8X') {
    return { width: 1 + bytes.readUIntLE(24, 3), height: 1 + bytes.readUIntLE(27, 3) };
  }
  if (bytes.toString('ascii', 12, 16) === 'VP8 ') {
    if (bytes[23] !== 0x2a || bytes.length < 30) return null;
    return { width: bytes.readUInt16LE(26) & 0x3fff, height: bytes.readUInt16LE(28) & 0x3fff };
  }
  if (bytes.toString('ascii', 12, 16) === 'VP8L') {
    if (bytes[20] !== 0x2f || bytes.length < 25) return null;
    const bits = bytes.readUInt32LE(21);
    return { width: (bits & 0x3fff) + 1, height: ((bits >>> 14) & 0x3fff) + 1 };
  }
  return null;
}

export async function GET(request) {
  try {
    const authorization = request.headers.get('authorization') || '';
    const token = authorization.startsWith('Bearer ') ? authorization.slice(7) : '';
    if (!token) return json({ error: 'נדרשת התחברות.' }, 401);
    const supabase = getServerClient();
    const { data: auth, error: authError } = await supabase.auth.getUser(token);
    if (authError || !auth?.user) return json({ error: 'נדרשת התחברות.' }, 401);
    const { data, error } = await supabase.from('business_image_assets')
      .select('id,kind,storage_path,public_url,byte_size,width,height,created_at')
      .eq('profile_id', auth.user.id).order('created_at');
    if (error) return json({ error: 'לא ניתן לטעון את אחסון התמונות.' }, 503);
    const total = (data || []).reduce((sum, item) => sum + Number(item.byte_size || 0), 0);
    return json({ assets: data || [], totalBytes: total, remainingBytes: Math.max(0, 2500000 - total), count: (data || []).length });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : 'שירות אחסון התמונות אינו זמין.' }, 503);
  }
}

export async function POST(request) {
  try {
    const authorization = request.headers.get('authorization') || '';
    const token = authorization.startsWith('Bearer ') ? authorization.slice(7) : '';
    if (!token) return json({ error: 'נדרשת התחברות.' }, 401);
    const supabase = getServerClient();
    const { data: auth, error: authError } = await supabase.auth.getUser(token);
    if (authError || !auth?.user) return json({ error: 'נדרשת התחברות.' }, 401);
    const profileId = auth.user.id;

    const form = await request.formData();
    const kind = String(form.get('kind') || '');
    const replaceId = String(form.get('replaceId') || '');
    const file = form.get('file');
    if (!['logo','cover','gallery'].includes(kind) || !(file instanceof Blob)) return json({ error: 'פרטי תמונה לא תקינים.' }, 400);

    const bytes = Buffer.from(await file.arrayBuffer());
    if (bytes.length < 12) return json({ error: 'פורמט תמונה לא נתמך.' }, 400);
    const dimensions = webpDimensions(bytes);
    if (!dimensions) return json({ error: 'יש להעלות קובץ WebP תקין.' }, 400);
    if (dimensions.width > 2400 || dimensions.height > 2400) return json({ error: 'מידות התמונה גדולות מדי.' }, 400);
    const kindLimit = kind === 'logo' ? 150000 : kind === 'cover' ? 400000 : 250000;
    if (bytes.length > kindLimit) return json({ error: 'גודל התמונה חורג מהמותר.' }, 413);

    const { data: reserved, error: reserveError } = await supabase.rpc('branding_asset_reserve', {
      p_profile_id: profileId,
      p_kind: kind,
      p_byte_size: bytes.length,
      p_replace_id: replaceId || null,
    });
    if (reserveError || reserved !== true) {
      const message = reserveError?.message?.includes('2.5 MB') ? 'חרגת ממכסת האחסון הכוללת של 2.5 MB.'
        : reserveError?.message?.includes('Eight') ? 'העסק הגיע למקסימום שמונה תמונות.'
        : reserveError?.message?.includes('logo') ? 'ניתן להעלות לוגו אחד בלבד.'
        : reserveError?.message?.includes('cover') ? 'ניתן להעלות תמונת כיסוי אחת בלבד.'
        : reserveError?.message?.includes('limit') ? 'גודל התמונה חורג מהמותר.'
        : 'לא ניתן לאשר את מכסת האחסון.';
      return json({ error: message }, 409);
    }

    const { data: existing, error: existingError } = await supabase.from('business_image_assets')
      .select('id,kind,storage_path,byte_size')
      .eq('profile_id', profileId);
    if (existingError) return json({ error: 'לא ניתן לבדוק את מכסת האחסון.' }, 503);
    const assets = existing || [];
    if (assets.length >= 8 && kind === 'gallery' && !replaceId) return json({ error: 'העסק הגיע למקסימום שמונה תמונות.' }, 409);
    if (kind === 'logo' && assets.some(asset => asset.kind === 'logo' && asset.id !== replaceId)) return json({ error: 'ניתן להעלות לוגו אחד בלבד.' }, 409);
    if (kind === 'cover' && assets.some(asset => asset.kind === 'cover' && asset.id !== replaceId)) return json({ error: 'ניתן להעלות תמונת כיסוי אחת בלבד.' }, 409);
    const replacing = replaceId ? assets.find(asset => asset.id === replaceId) : null;
    if (replaceId && !replacing) return json({ error: 'התמונה להחלפה אינה קיימת.' }, 404);
    const oldSize = replacing?.byte_size || 0;
    const total = assets.reduce((sum, asset) => sum + Number(asset.byte_size || 0), 0);
    if (total - oldSize + bytes.length > 2500000) return json({ error: 'חרגת ממכסת האחסון הכוללת של 2.5 MB.' }, 413);

    const replacementName = replacing?.storage_path?.split('/').pop();
    const fileName = replacementName || `${kind}-${crypto.randomUUID()}.webp`;
    const storagePath = `${profileId}/${fileName}`;
    const { error: uploadError } = await supabase.storage.from('business-branding').upload(storagePath, bytes, {
      contentType: 'image/webp', upsert: Boolean(replacing), cacheControl: '3600',
    });
    if (uploadError) {
      console.error('Branding storage upload failure', uploadError.message || uploadError.error || 'UNKNOWN');
      return json({ error: 'לא ניתן להעלות את התמונה.' }, 503);
    }

    const publicUrl = `${process.env.NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/business-branding/${storagePath}`;
    const assetPayload = { profile_id: profileId, kind, storage_path: storagePath, public_url: publicUrl, mime_type: 'image/webp', byte_size: bytes.length, width: dimensions.width, height: dimensions.height };
    let assetError;
    if (replacing) {
      const result = await supabase.from('business_image_assets').update(assetPayload).eq('id', replacing.id).eq('profile_id', profileId).select('*').single();
      assetError = result.error;
      if (!assetError) {
        await supabase.from('profiles').update(kind === 'logo' ? { logo_url: publicUrl } : kind === 'cover' ? { cover_url: publicUrl } : {}).eq('id', profileId);
        if (kind === 'gallery') {
          const gallery = assets.filter(asset => asset.kind === 'gallery').map(asset => asset.public_url);
          const nextGallery = gallery.map(url => url === replacing.public_url ? publicUrl : url);
          await supabase.from('profiles').update({ gallery_urls: nextGallery }).eq('id', profileId);
        }
      }
    } else {
      const result = await supabase.from('business_image_assets').insert(assetPayload).select('*').single();
      assetError = result.error;
      if (!assetError) {
        await supabase.from('profiles').update(kind === 'logo' ? { logo_url: publicUrl } : kind === 'cover' ? { cover_url: publicUrl } : {}).eq('id', profileId);
        if (kind === 'gallery') await supabase.from('profiles').update({ gallery_urls: [...assets.filter(asset => asset.kind === 'gallery').map(asset => asset.public_url), publicUrl] }).eq('id', profileId);
      }
    }
    if (assetError) {
      await supabase.storage.from('business-branding').remove([storagePath]);
      return json({ error: 'לא ניתן לשמור את פרטי התמונה.' }, 503);
    }
    return json({ ok: true, publicUrl, storagePath, dimensions, byteSize: bytes.length });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : 'לא ניתן להעלות את התמונה.' }, 503);
  }
}

export async function DELETE(request) {
  try {
    const authorization = request.headers.get('authorization') || '';
    const token = authorization.startsWith('Bearer ') ? authorization.slice(7) : '';
    if (!token) return json({ error: 'נדרשת התחברות.' }, 401);
    const supabase = getServerClient();
    const { data: auth, error: authError } = await supabase.auth.getUser(token);
    if (authError || !auth?.user) return json({ error: 'נדרשת התחברות.' }, 401);
    const body = await request.json();
    const assetId = typeof body.assetId === 'string' ? body.assetId : '';
    if (!assetId) return json({ error: 'פרטי מחיקה לא תקינים.' }, 400);
    const { data: asset, error } = await supabase.from('business_image_assets').select('*').eq('id', assetId).eq('profile_id', auth.user.id).maybeSingle();
    if (error) return json({ error: 'לא ניתן לבדוק את התמונה.' }, 503);
    if (!asset) return json({ error: 'התמונה לא נמצאה.' }, 404);
    const { error: dbError } = await supabase.from('business_image_assets').delete().eq('id', asset.id).eq('profile_id', auth.user.id);
    if (dbError) return json({ error: 'לא ניתן לעדכן את רשימת התמונות.' }, 503);
    const { error: deleteError } = await supabase.storage.from('business-branding').remove([asset.storage_path]);
    if (deleteError) return json({ error: 'התמונה הוסרה מהפרופיל אך מחיקת הקובץ נכשלה.' }, 503);
    await supabase.from('profiles').update(asset.kind === 'logo' ? { logo_url: null } : asset.kind === 'cover' ? { cover_url: null } : {}).eq('id', auth.user.id);
    if (asset.kind === 'gallery') {
      const { data: remaining } = await supabase.from('business_image_assets').select('public_url').eq('profile_id', auth.user.id).eq('kind', 'gallery');
      await supabase.from('profiles').update({ gallery_urls: (remaining || []).map(item => item.public_url) }).eq('id', auth.user.id);
    }
    return json({ ok: true });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : 'לא ניתן למחוק את התמונה.' }, 503);
  }
}
