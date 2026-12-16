import { BadRequestException } from '@nestjs/common';

const MAX_BASE64_LENGTH = 300_000; // ~220KB of actual image data
const JPEG_MAGIC = [0xff, 0xd8, 0xff];
const PNG_MAGIC = [0x89, 0x50, 0x4e, 0x47];

// Anyone with a valid session could otherwise POST an arbitrarily large
// or non-image blob into an "avatar"/"logo" field. This checks the
// actual bytes (not just trusting a claimed content-type) so the stored
// column only ever holds what it says it holds.
export function assertValidImageBase64(base64: string, fieldName = 'image'): void {
  if (base64.length > MAX_BASE64_LENGTH) {
    throw new BadRequestException(`${fieldName} is too large - please use a smaller photo`);
  }

  let bytes: Buffer;
  try {
    bytes = Buffer.from(base64, 'base64');
  } catch {
    throw new BadRequestException(`${fieldName} is not valid base64 data`);
  }

  const isJpeg = JPEG_MAGIC.every((b, i) => bytes[i] === b);
  const isPng = PNG_MAGIC.every((b, i) => bytes[i] === b);
  if (!isJpeg && !isPng) {
    throw new BadRequestException(`${fieldName} must be a JPEG or PNG image`);
  }
}
