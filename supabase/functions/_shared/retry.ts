// 결과가 다시 시도할 상태면 잠시 기다린 뒤 정해진 횟수까지 반복

export interface RetryOptions {
  attempts: number;
  delayMs: number;
}

export async function retryWhile<T>(
  operation: () => Promise<T>,
  shouldRetry: (result: T) => boolean,
  options: RetryOptions,
): Promise<T> {
  let result = await operation();
  for (
    let attempt = 1;
    attempt < options.attempts && shouldRetry(result);
    attempt++
  ) {
    await new Promise((resolve) => setTimeout(resolve, options.delayMs));
    result = await operation();
  }
  return result;
}
