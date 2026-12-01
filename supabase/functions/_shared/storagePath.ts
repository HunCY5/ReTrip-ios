// 회원별 저장 파일 경로 규칙
// - 회원 파일은 버킷 안의 회원 id(소문자) 폴더에 저장 (앱 업로드 경로와 같은 규칙)

const PATH_SEPARATOR = "/";
const PARENT_DIRECTORY = "..";

export function memberFolder(memberId: string): string {
  return memberId.toLowerCase();
}

// 회원 폴더 안의 파일 경로
export function memberFilePath(memberId: string, fileName: string): string {
  return `${memberFolder(memberId)}${PATH_SEPARATOR}${fileName}`;
}

// 경로가 해당 회원 폴더 안의 파일인지 확인
export function isMemberFilePath(path: string, memberId: string): boolean {
  const prefix = `${memberFolder(memberId)}${PATH_SEPARATOR}`;
  return path.startsWith(prefix) &&
    path.length > prefix.length &&
    !path.split(PATH_SEPARATOR).includes(PARENT_DIRECTORY);
}
