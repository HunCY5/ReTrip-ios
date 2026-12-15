// 음악 장르·보컬 규칙
// - 값은 DB의 genre_type, vocal_gender와 같은 문자열 사용
// - 가사 포함 여부는 장르로 결정 (DB album_music_genre_lyrics_check와 같은 기준)

// 가사가 들어가는 장르
const LYRICS_GENRES = [
  "POP",
  "K_POP",
  "J_POP",
  "ACOUSTIC",
  "BALLAD",
  "INDIE",
  "ROCK",
  "JAZZ",
  "R_AND_B",
] as const;

// 연주곡 장르
const INSTRUMENTAL_GENRES = [
  "LO_FI",
  "AMBIENT",
  "CINEMATIC",
  "NEW_AGE",
  "JAZZ_NO_VOCAL",
  "BOSSA_NOVA",
  "TROPICAL_HOUSE",
  "DEEP_HOUSE",
  "CHILLOUT",
] as const;

const VOCAL_GENDERS = ["M", "F", "N"] as const;

export type Genre =
  | typeof LYRICS_GENRES[number]
  | typeof INSTRUMENTAL_GENRES[number];

// M: 남성, F: 여성, N: 보컬 없음
export type VocalGender = typeof VOCAL_GENDERS[number];

export function isGenre(value: unknown): value is Genre {
  return typeof value === "string" &&
    ([...LYRICS_GENRES, ...INSTRUMENTAL_GENRES] as readonly string[]).includes(
      value,
    );
}

export function isVocalGender(value: unknown): value is VocalGender {
  return typeof value === "string" &&
    (VOCAL_GENDERS as readonly string[]).includes(value);
}

export function hasLyrics(genre: Genre): boolean {
  return (LYRICS_GENRES as readonly string[]).includes(genre);
}

// 가사 포함 장르는 보컬 성별 필수, 연주곡 장르는 보컬 없음만 허용 (DB album_music_vocal_check와 같은 기준)
export function isValidVocalGender(
  genre: Genre,
  vocalGender: VocalGender,
): boolean {
  return hasLyrics(genre) ? vocalGender !== "N" : vocalGender === "N";
}
