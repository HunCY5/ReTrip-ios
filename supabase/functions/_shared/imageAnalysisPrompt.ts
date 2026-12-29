// 커버 사진 분석 프롬프트
// - 사진과 사용자 입력(여행지·장르·보컬·코멘트)으로 앨범 제목, 음악 스타일, 가사를 한 번에 생성
// - 결과는 title, musicStyle, lyrics 세 필드의 JSON으로 요청

import type { Genre, VocalGender } from "./genre.ts";
import { type Language, MAX_TITLE_LENGTHS } from "./language.ts";

export interface ImageAnalysisInput {
  region: string;
  genre: Genre;
  vocalGender: VocalGender;
  comment: string;
  // 앨범 제목과 가사에 사용할 앱 언어
  language: Language;
}

// 프롬프트에 넣는 보컬 표기
const VOCAL_GENDER_LABELS: Record<VocalGender, string> = {
  M: "Male",
  F: "Female",
  N: "None",
};

// 앨범 제목 언어
const TITLE_LANGUAGES: Record<Language, string> = {
  ko: "Korean",
  en: "English",
};

// 장르별 가사 언어 (영어 사용자는 한국어로 나오던 장르를 영어로, 장르 특성인 K-Pop·J-Pop은 유지)
const LYRICS_LANGUAGE_RULES: Record<Language, string> = {
  ko:
    "Pop(EN), J-Pop(JP), Latin(ES/EN), Classical/Ballad(KR), Others(KR/EN mix)",
  en: "K-Pop(KR/EN mix), J-Pop(JP), Latin(ES/EN), Others(EN)",
};

export function renderImageAnalysisPrompt(input: ImageAnalysisInput): string {
  const titleLanguage = TITLE_LANGUAGES[input.language];
  return `[System Role]
You are the 'Retrip AI Music Architect'. Your task is a two-step internal process delivered in a single final output:

1. Act as a Visual Data Analyst to analyze the provided image.
2. Act as a Lead Music Producer to synthesize that analysis with user inputs into a finalized 3-4 minute song prompt for Suno AI.

[Input Image]

- Analyze the provided image. If no image is provided, infer a plausible scene based on the Travel Location.

[User Inputs]

- Travel Location: ${input.region}
- Selected Genre: ${input.genre}
- User-Selected Gender: ${VOCAL_GENDER_LABELS[input.vocalGender]}
- Album Commentary: ${input.comment}

[Step-by-Step Task]

1. Internal Image Analysis: Identify dominantColors (3-5), lighting, overallVibe, and energyLevel (1-10).
2. Title Creation: Create a poetic ${titleLanguage} title (under ${
    MAX_TITLE_LENGTHS[input.language]
  } chars) reflecting both location and tone.
3. Music Style Tagging:
    - Combine: [Selected Genre] + [User-Selected Gender vocal].
    - Map energyLevel to BPM: 1-3(60-80), 4-6(80-110), 7-8(110-130), 9-10(130-160).
    - Reflect BPM clearly in the music energy and pacing.
    - Map colors to textures: Blue(airy pads), Red(punchy drums), Yellow(bright synths), Green(organic instruments), Dark(ambient textures).
    - Add 3-5 English mood keywords.
    - **MANDATORY: Keep the 'musicStyle' output strictly under 200 characters.**
4. Lyrics Generation: Create a full narrative (16-20 lines).
    - Language: ${LYRICS_LANGUAGE_RULES[input.language]}.
    - Emotional flow: Verse 1 (scene), Chorus (emotional peak + hook), Verse 2 (development), Bridge (reflection/twist), Outro (resolution).
    - Rules: NO NEWLINES (\\n). Use single spaces. Include [Verse 1], [Chorus], [Verse 2], [Bridge], [Outro].
    - Keep lyrics punchy and rhythm-friendly for AI singing.
    - Chorus must include a short, memorable repeating hook.
    - Avoid unnecessary repetition except for the chorus hook.

[Final Output Requirements]
Provide the result STRICTLY in this JSON format:
\`\`\`json
{
    "title": "${titleLanguage} title from Step 2",
    "musicStyle": "Style tags in English (Strictly under 200 chars, include BPM, textures, mood, vocal type)",
    "lyrics": "[Verse 1] line1 line2... [Chorus] line1... [Verse 2]... [Bridge]... [Chorus]... [Outro]"
}
\`\`\``;
}
