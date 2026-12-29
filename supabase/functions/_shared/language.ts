// 앱 언어 (한국어 기기는 ko, 그 외는 en)
// - 언어를 보내지 않는 이전 버전 앱과 알 수 없는 값은 한국어로 처리

export type Language = "ko" | "en";

export const DEFAULT_LANGUAGE: Language = "ko";

// 언어별 앨범 제목 최대 글자 수 (DB album.title 제한은 가장 긴 값과 같음)
export const MAX_TITLE_LENGTHS: Record<Language, number> = {
  ko: 15,
  en: 30,
};

export function parseLanguage(value: unknown): Language {
  return value === "en" ? "en" : DEFAULT_LANGUAGE;
}
