export const MAX_UPLOAD_MB = 10;
export const RETRIES = 4;

export interface UploadResult {
  url: string;
  bytes: number;
}

export async function upload(file: Blob, endpoint: string): Promise<UploadResult> {
  if (file.size > MAX_UPLOAD_MB * 1024 * 1024) {
    throw new Error("file too large");
  }
  let lastError: unknown;
  for (let attempt = 0; attempt < RETRIES; attempt++) {
    try {
      const res = await fetch(endpoint, { method: "POST", body: file });
      if (!res.ok) throw new Error(`upload failed: ${res.status}`);
      const body = await res.json();
      return { url: body.url, bytes: file.size };
    } catch (err) {
      lastError = err;
    }
  }
  throw lastError;
}
