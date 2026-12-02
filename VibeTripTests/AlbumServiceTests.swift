//
//  AlbumServiceTests.swift
//  VibeTrip
//
//  Created by CHOI on 3/31/26.
//

import XCTest
import Combine
@testable import VibeTrip

// MARK: - MockAPIClient

// 테스트용 Mock -> APIClientProtocol 대체
// requestResult: request() 호출 시 반환할 성공 or 실패 결과 주입
// uploadResult:  upload()  호출 시 반환할 성공 or 실패 결과 주입
final class MockAPIClient: APIClientProtocol {

    // request 호출 시 반환할 결과 -> Any로 보관 후 T로 캐스팅
    var requestResult: Result<Any, Error> = .failure(APIClientError.decodingFailed)

    // upload 호출 시 반환할 결과
    var uploadResult: Result<AlbumCreateResponse, Error> = .success(AlbumCreateResponse(albumId: 0))

    // 호출 횟수 및 마지막으로 전달된 endpoint 기록
    private(set) var requestCallCount = 0
    private(set) var uploadCallCount = 0
    private(set) var capturedEndpoints: [APIEndpoint] = []
    private(set) var capturedUploadFormData: MultipartFormData?

    var sessionExpiredPublisher: AnyPublisher<Void, Never> {
        PassthroughSubject<Void, Never>().eraseToAnyPublisher()
    }

    func request<T: Decodable>(_ endpoint: APIEndpoint) async throws -> T {
        requestCallCount += 1
        capturedEndpoints.append(endpoint)
        switch requestResult {
        case .success(let value):
            guard let typed = value as? T else {
                throw APIClientError.decodingFailed
            }
            return typed
        case .failure(let error):
            throw error
        }
    }

    func upload<T: Decodable>(_ endpoint: APIEndpoint, formData: MultipartFormData) async throws -> T {
        uploadCallCount += 1
        capturedUploadFormData = formData
        switch uploadResult {
        case .success(let response):
            guard let typed = response as? T else {
                throw APIClientError.decodingFailed
            }
            return typed
        case .failure(let error):
            throw error
        }
    }

    // perform 호출 시 반환할 결과
    var performResult: Result<Void, Error> = .success(())
    private(set) var performCallCount = 0

    func perform(_ endpoint: APIEndpoint) async throws {
        performCallCount += 1
        capturedEndpoints.append(endpoint)
        if case .failure(let error) = performResult { throw error }
    }

    // performUpload 호출 시 반환할 결과
    var performUploadResult: Result<Void, Error> = .success(())
    private(set) var performUploadCallCount = 0
    private(set) var capturedFormData: MultipartFormData?

    func performUpload(_ endpoint: APIEndpoint, formData: MultipartFormData) async throws {
        performUploadCallCount += 1
        capturedEndpoints.append(endpoint)
        capturedFormData = formData
        if case .failure(let error) = performUploadResult { throw error }
    }
}
