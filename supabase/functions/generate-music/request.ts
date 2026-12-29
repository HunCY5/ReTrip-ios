// 음악 생성 요청 본문 검증
// - 앨범 id, 장르, 보컬 성별을 받고 장르·보컬 조합이 DB 제약에 맞는지 확인
// - 앱 언어를 보내지 않는 이전 버전 앱은 한국어로 처리

import {
  type Genre,
  isGenre,
  isValidVocalGender,
  isVocalGender,
  type VocalGender,
} from "../_shared/genre.ts";
import { type Language, parseLanguage } from "../_shared/language.ts";

export interface GenerateMusicRequest {
  albumId: number;
  genre: Genre;
  vocalGender: VocalGender;
  language: Language;
}

// 올바른 요청이면 값 반환, 아니면 null
export function parseGenerateMusicRequest(
  body: unknown,
): GenerateMusicRequest | null {
  const { albumId, genre, vocalGender, language } = (body ?? {}) as Record<
    string,
    unknown
  >;
  if (
    typeof albumId !== "number" || !Number.isInteger(albumId) || albumId <= 0
  ) {
    return null;
  }
  if (!isGenre(genre) || !isVocalGender(vocalGender)) {
    return null;
  }
  if (!isValidVocalGender(genre, vocalGender)) {
    return null;
  }
  return { albumId, genre, vocalGender, language: parseLanguage(language) };
}
