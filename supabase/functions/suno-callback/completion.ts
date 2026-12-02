// 완료 반영 규칙
// - 음악 파일은 작업마다 같은 이름으로 저장해 중복 콜백·재시도가 같은 파일을 덮어씀
// - 반영 대상: 아직 완료되지 않은 음악, 또는 이 작업의 파일로 이미 완료된 음악
//   (앞선 반영 요청이 실제로는 저장됐는데 응답만 잃은 경우에도 다시 시도하면 같은 행이 반영 대상으로 잡힘)

export const COMPLETED_STATUS = "COMPLETED";

const MUSIC_FILE_EXTENSION = "mp3";
// 저장 경로에 그대로 쓰므로 영문·숫자·`-`·`_`로 된 작업 식별자만 허용
const SAFE_TASK_ID = /^[A-Za-z0-9_-]+$/;

export function musicFileName(taskId: string): string | null {
  return SAFE_TASK_ID.test(taskId) ? `${taskId}.${MUSIC_FILE_EXTENSION}` : null;
}

export function completableMusicFilter(musicPath: string): string {
  return `status.neq.${COMPLETED_STATUS},music_path.eq."${musicPath}"`;
}
