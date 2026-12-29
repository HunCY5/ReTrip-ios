//
//  AlbumServiceSupabaseTests.swift
//  VibeTripTests
//
//  Created by CHOI on 11/24/26.
//

// 앨범 목록·생성·상세·수정·삭제의 Supabase 요청 구성과 응답 변환 검증
// - 실제 네트워크 대신 SupabaseStubURLProtocol이 요청 경로·메서드별 응답 반환

import XCTest
import Supabase
@testable import VibeTrip

final class AlbumServiceSupabaseTests: XCTestCase {

    // MARK: - Constants

    private enum Constants {
        static let memberId = "8f1c2d3e-4b5a-4c6d-8e7f-9a0b1c2d3e4f"
        static let pageLimit = 2
        static let cursor = 5
        static let albumId = 42
        static let storagePublicPrefix = "https://test.supabase.co/storage/v1/object/public"
    }

    private enum Path {
        static let albumCardView = "/rest/v1/album_card_view"
        static let album = "/rest/v1/album"
        static let coversObjectPrefix = "/storage/v1/object/covers/"
        static let removeCovers = "/storage/v1/object/covers"
        static let removeLogImages = "/storage/v1/object/log-images"
        static let removeMusic = "/storage/v1/object/music"
        static let generateMusic = "/functions/v1/generate-music"
        static let reportMusic = "/functions/v1/report-music"
    }

    // MARK: - Properties

    private var client: SupabaseClient!
    private var sut: AlbumService!

    // MARK: - Lifecycle

    override func setUp() {
        super.setUp()
        SupabaseStubURLProtocol.reset()
        client = SupabaseTestClient.make()
        sut = AlbumService(supabase: client)
    }

    override func tearDown() {
        SupabaseStubURLProtocol.reset()
        client = nil
        sut = nil
        super.tearDown()
    }

    // MARK: - fetchAlbums

    // 조회 결과 -> 카드 변환 (빈 제목은 생성 중 nil, 파일 경로는 공개 URL)
    func test_fetchAlbums_mapsRowsToCards() async throws {
        let json = """
        [
          {"id":7,"title":"오사카의 밤","region":"일본 오사카","travel_start_date":"2026-01-12","travel_end_date":"2026-01-15",
           "cover_image_path":"\(Constants.memberId)/cover.jpg","log_image_count":4,
           "preview_log_image_paths":["\(Constants.memberId)/log1.jpg","\(Constants.memberId)/log2.jpg"]},
          {"id":6,"title":"","region":"부산","travel_start_date":"2026-02-01","travel_end_date":"2026-02-02",
           "cover_image_path":"\(Constants.memberId)/cover2.jpg","log_image_count":0,"preview_log_image_paths":[]}
        ]
        """
        SupabaseStubURLProtocol.handler = { request in
            SupabaseStub.response(json, headers: ["Content-Range": "0-1/2"], for: request)
        }

        let result = try await sut.fetchAlbums(cursor: nil, limit: Constants.pageLimit)

        XCTAssertEqual(result.content.count, 2)
        XCTAssertEqual(result.totalCount, 2)
        XCTAssertFalse(result.hasNext)

        let first = result.content[0]
        XCTAssertEqual(first.id, 7)
        XCTAssertEqual(first.title, "오사카의 밤")
        XCTAssertEqual(first.location, "일본 오사카")
        XCTAssertEqual(first.startDate, "2026-01-12")
        XCTAssertEqual(first.endDate, "2026-01-15")
        XCTAssertEqual(first.coverImageUrl?.absoluteString, "\(Constants.storagePublicPrefix)/covers/\(Constants.memberId)/cover.jpg")
        XCTAssertEqual(first.logImageCount, 4)
        XCTAssertEqual(
            first.previewLogImages.map(\.imageUrl.absoluteString),
            [
                "\(Constants.storagePublicPrefix)/log-images/\(Constants.memberId)/log1.jpg",
                "\(Constants.storagePublicPrefix)/log-images/\(Constants.memberId)/log2.jpg"
            ]
        )
        XCTAssertNil(result.content[1].title)
    }

    // limit보다 1개 더 조회되면 다음 페이지 있음 + limit 개수만 반환
    func test_fetchAlbums_extraRow_setsHasNextAndTrims() async throws {
        let json = "[\(Self.cardJSON(id: 9)),\(Self.cardJSON(id: 8)),\(Self.cardJSON(id: 7))]"
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(json, for: $0) }

        let result = try await sut.fetchAlbums(cursor: nil, limit: Constants.pageLimit)

        XCTAssertTrue(result.hasNext)
        XCTAssertEqual(result.content.map(\.id), [9, 8])
    }

    // cursor -> 해당 id보다 작은 앨범만, 최신순, limit + 1개 요청
    func test_fetchAlbums_cursor_buildsQuery() async throws {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response("[]", for: $0) }

        _ = try await sut.fetchAlbums(cursor: Constants.cursor, limit: Constants.pageLimit)

        let request = try XCTUnwrap(SupabaseStubURLProtocol.capturedRequests.last)
        XCTAssertEqual(request.url?.path, Path.albumCardView)
        XCTAssertEqual(SupabaseStub.queryValue("id", in: request), "lt.\(Constants.cursor)")
        XCTAssertEqual(SupabaseStub.queryValue("order", in: request)?.hasPrefix("id.desc"), true)
        XCTAssertEqual(SupabaseStub.queryValue("limit", in: request), String(Constants.pageLimit + 1))
    }

    // 첫 페이지는 id 조건 없이 조회
    func test_fetchAlbums_withoutCursor_hasNoIdFilter() async throws {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response("[]", for: $0) }

        let result = try await sut.fetchAlbums(cursor: nil, limit: Constants.pageLimit)

        let request = try XCTUnwrap(SupabaseStubURLProtocol.capturedRequests.last)
        XCTAssertNil(SupabaseStub.queryValue("id", in: request))
        XCTAssertTrue(result.content.isEmpty)
        XCTAssertFalse(result.hasNext)
    }

    // 서버 오류 -> throw
    func test_fetchAlbums_serverError_throws() async {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(Self.errorJSON, statusCode: 500, for: $0) }

        do {
            _ = try await sut.fetchAlbums(cursor: nil, limit: Constants.pageLimit)
            XCTFail("에러가 throw되어야 합니다")
        } catch {}
    }

    // MARK: - createAlbum

    // 커버 업로드 -> 앨범 추가 -> 음악 생성 요청 순서로 진행, 추가한 앨범 id 반환
    func test_createAlbum_success_uploadsCoverInsertsAlbumAndRequestsMusic() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler()

        let response = try await sut.createAlbum(request: Self.makeCreateRequest())

        XCTAssertEqual(response.albumId, Constants.albumId)
        let requests = SupabaseStubURLProtocol.capturedRequests
        XCTAssertEqual(requests.map(\.httpMethod), ["POST", "POST", "POST"])

        let upload = requests[0]
        let uploadedPath = String(try XCTUnwrap(upload.url?.path.dropFirst(Path.coversObjectPrefix.count)))
        XCTAssertTrue(uploadedPath.hasPrefix("\(Constants.memberId)/"))

        let insert = requests[1]
        XCTAssertEqual(insert.url?.path, Path.album)
        let insertBody = try SupabaseStub.jsonBody(of: insert)
        XCTAssertEqual((insertBody["member_id"] as? String)?.lowercased(), Constants.memberId)
        XCTAssertEqual(insertBody["region"] as? String, "일본 오사카")
        XCTAssertEqual(insertBody["comment"] as? String, "즐거운 여행")
        XCTAssertEqual(insertBody["cover_image_path"] as? String, uploadedPath)
        XCTAssertNotNil(insertBody["travel_start_date"] as? String)
        XCTAssertNotNil(insertBody["travel_end_date"] as? String)
        XCTAssertNil(insertBody["title"])

        let musicRequest = requests[2]
        XCTAssertEqual(musicRequest.url?.path, Path.generateMusic)
        let musicBody = try SupabaseStub.jsonBody(of: musicRequest)
        XCTAssertEqual(musicBody["albumId"] as? Int, Constants.albumId)
        XCTAssertEqual(musicBody["genre"] as? String, "K_POP")
        XCTAssertEqual(musicBody["vocalGender"] as? String, "F")
        // 앨범 제목과 가사를 만들 앱 언어 (테스트는 한국어 환경)
        XCTAssertEqual(musicBody["language"] as? String, "ko")
    }

    // 가사 없는 재즈 -> 연주곡 장르와 보컬 없음으로 음악 생성 요청
    func test_createAlbum_excludeLyricsJazz_requestsInstrumentalMusic() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler()

        _ = try await sut.createAlbum(
            request: Self.makeCreateRequest(lyricsOption: .exclude, vocalGender: nil, genre: .jazz)
        )

        let musicRequest = try XCTUnwrap(
            SupabaseStubURLProtocol.capturedRequests.first { $0.url?.path == Path.generateMusic }
        )
        let musicBody = try SupabaseStub.jsonBody(of: musicRequest)
        XCTAssertEqual(musicBody["genre"] as? String, "JAZZ_NO_VOCAL")
        XCTAssertEqual(musicBody["vocalGender"] as? String, "N")
    }

    // 커버 업로드 중 네트워크 오류 -> 앨범 추가 없이 networkError
    func test_createAlbum_uploadNetworkError_throwsNetworkErrorWithoutInsert() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler(upload: { _ in
            throw URLError(.notConnectedToInternet)
        })

        await Self.assertCreateAlbumThrows(sut, .networkError)

        XCTAssertFalse(SupabaseStubURLProtocol.capturedRequests.contains { $0.url?.path == Path.album })
    }

    // DB가 앨범 추가를 거절 -> 올린 커버 정리 후 serverError, 음악 생성 요청 없음
    func test_createAlbum_insertRejected_removesCoverAndThrowsServerError() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler(insert: {
            SupabaseStub.response(Self.rejectedJSON, statusCode: 400, for: $0)
        })

        await Self.assertCreateAlbumThrows(sut, .serverError)

        let requests = SupabaseStubURLProtocol.capturedRequests
        let upload = try XCTUnwrap(requests.first { $0.url?.path.hasPrefix(Path.coversObjectPrefix) == true })
        let uploadedPath = String(try XCTUnwrap(upload.url?.path.dropFirst(Path.coversObjectPrefix.count)))
        let remove = try XCTUnwrap(requests.first { $0.url?.path == Path.removeCovers })
        XCTAssertEqual(try SupabaseStub.removedPaths(of: remove), [uploadedPath])
        XCTAssertFalse(requests.contains { $0.url?.path == Path.generateMusic })
    }

    // 앨범 추가 응답을 받지 못함 -> 이미 저장됐을 수 있어 커버 유지, networkError
    func test_createAlbum_insertNetworkError_keepsCoverAndThrowsNetworkError() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler(insert: { _ in
            throw URLError(.networkConnectionLost)
        })

        await Self.assertCreateAlbumThrows(sut, .networkError)

        XCTAssertFalse(SupabaseStubURLProtocol.capturedRequests.contains { $0.httpMethod == "DELETE" })
    }

    // 음악 생성 요청 실패 -> 만든 앨범과 커버 정리 후 serverError
    func test_createAlbum_musicRequestFails_deletesAlbumAndCover() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler(generateMusic: {
            SupabaseStub.response(Self.errorJSON, statusCode: 500, for: $0)
        })

        await Self.assertCreateAlbumThrows(sut, .serverError)

        let requests = SupabaseStubURLProtocol.capturedRequests
        let deleteAlbum = try XCTUnwrap(requests.first { $0.httpMethod == "DELETE" && $0.url?.path == Path.album })
        XCTAssertEqual(SupabaseStub.queryValue("id", in: deleteAlbum), "eq.\(Constants.albumId)")

        let upload = try XCTUnwrap(requests.first { $0.url?.path.hasPrefix(Path.coversObjectPrefix) == true })
        let uploadedPath = String(try XCTUnwrap(upload.url?.path.dropFirst(Path.coversObjectPrefix.count)))
        let removeCover = try XCTUnwrap(requests.first { $0.url?.path == Path.removeCovers })
        XCTAssertEqual(try SupabaseStub.removedPaths(of: removeCover), [uploadedPath])
    }

    // 로그인 세션 없음 -> unauthorized
    func test_createAlbum_withoutSession_throwsUnauthorized() async throws {
        SupabaseStubURLProtocol.handler = Self.createHandler()

        await Self.assertCreateAlbumThrows(sut, .unauthorized)
    }

    // 음악 생성 요청에서 서버가 인증을 거부 -> unauthorized
    func test_createAlbum_musicRequestUnauthorized_throwsUnauthorized() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler(generateMusic: {
            SupabaseStub.response(Self.errorJSON, statusCode: 401, for: $0)
        })

        await Self.assertCreateAlbumThrows(sut, .unauthorized)
    }

    // 하루 생성 횟수 초과 -> 만든 앨범과 커버 정리 후 dailyLimitExceeded
    func test_createAlbum_dailyLimitExceeded_deletesAlbumAndCover() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler(generateMusic: {
            SupabaseStub.response(Self.errorJSON, statusCode: 429, for: $0)
        })

        await Self.assertCreateAlbumThrows(sut, .dailyLimitExceeded)

        let requests = SupabaseStubURLProtocol.capturedRequests
        XCTAssertTrue(requests.contains { $0.httpMethod == "DELETE" && $0.url?.path == Path.album })
        XCTAssertTrue(requests.contains { $0.url?.path == Path.removeCovers })
    }

    // 음악 생성 요청 중 네트워크 오류 -> 앨범 정리 후 재시도 가능한 networkError
    func test_createAlbum_musicRequestNetworkError_deletesAlbumAndThrowsNetworkError() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler(generateMusic: { _ in
            throw URLError(.timedOut)
        })

        await Self.assertCreateAlbumThrows(sut, .networkError)

        XCTAssertTrue(SupabaseStubURLProtocol.capturedRequests.contains {
            $0.httpMethod == "DELETE" && $0.url?.path == Path.album
        })
    }

    // 앨범 정리 실패 -> 다른 곳에서 쓰일 수 있는 커버는 유지
    func test_createAlbum_albumCleanupFails_keepsCover() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = Self.createHandler(
            generateMusic: { SupabaseStub.response(Self.errorJSON, statusCode: 500, for: $0) },
            deleteAlbum: { _ in throw URLError(.networkConnectionLost) }
        )

        await Self.assertCreateAlbumThrows(sut, .serverError)

        XCTAssertFalse(SupabaseStubURLProtocol.capturedRequests.contains { $0.url?.path == Path.removeCovers })
    }

    // MARK: - fetchAlbum

    // 음악 생성 완료 -> 재생 URL 및 수정 화면 미리 채우기 값 제공
    func test_fetchAlbum_completedMusic_mapsDetail() async throws {
        let json = Self.detailJSON(music: """
        {"genre":"K_POP","with_lyrics":true,"vocal_gender":"F","status":"COMPLETED","music_path":"\(Constants.memberId)/song.mp3"}
        """)
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(json, for: $0) }

        let detail = try await sut.fetchAlbum(albumId: Constants.albumId)

        let request = try XCTUnwrap(SupabaseStubURLProtocol.capturedRequests.last)
        XCTAssertEqual(request.url?.path, Path.album)
        XCTAssertEqual(SupabaseStub.queryValue("id", in: request), "eq.\(Constants.albumId)")
        XCTAssertEqual(detail.title, "오사카의 밤")
        XCTAssertEqual(detail.region, "일본 오사카")
        XCTAssertEqual(detail.travelStartDate, "2026-01-12")
        XCTAssertEqual(detail.travelEndDate, "2026-01-15")
        XCTAssertEqual(detail.comment, "즐거운 여행")
        XCTAssertEqual(detail.coverImageUrl?.absoluteString, "\(Constants.storagePublicPrefix)/covers/\(Constants.memberId)/cover.jpg")
        XCTAssertEqual(detail.musicUrl?.absoluteString, "\(Constants.storagePublicPrefix)/music/\(Constants.memberId)/song.mp3")
        XCTAssertEqual(detail.genre, .kPop)
        XCTAssertEqual(detail.vocalGender, .female)
        XCTAssertTrue(detail.withLyrics)
    }

    // 음악 생성 중 -> 재생 URL 없음 (화면에서 생성 중으로 판단)
    func test_fetchAlbum_creatingMusic_hasNoMusicUrl() async throws {
        let json = Self.detailJSON(music: """
        {"genre":"LO_FI","with_lyrics":false,"vocal_gender":"N","status":"CREATING","music_path":null}
        """)
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(json, for: $0) }

        let detail = try await sut.fetchAlbum(albumId: Constants.albumId)

        XCTAssertNil(detail.musicUrl)
        XCTAssertEqual(detail.musicStatus, .creating)
        XCTAssertFalse(detail.isMusicGenerationFailed)
        XCTAssertEqual(detail.genre, .loFi)
        XCTAssertNil(detail.vocalGender)
        XCTAssertFalse(detail.withLyrics)
    }

    // 처음 생성에 실패해 음악 파일 없음 -> 재생 URL 없음 + 생성 실패
    func test_fetchAlbum_failedWithoutMusic_isGenerationFailed() async throws {
        let json = Self.detailJSON(music: """
        {"genre":"POP","with_lyrics":true,"vocal_gender":"M","status":"FAILED","music_path":null}
        """)
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(json, for: $0) }

        let detail = try await sut.fetchAlbum(albumId: Constants.albumId)

        XCTAssertNil(detail.musicUrl)
        XCTAssertEqual(detail.musicStatus, .failed)
        XCTAssertTrue(detail.isMusicGenerationFailed)
    }

    // 재생성 실패로 이전 음악 파일이 남아 있음 -> 이전 음악 재생, 생성 실패로 보지 않음
    func test_fetchAlbum_failedRegeneration_keepsPreviousMusic() async throws {
        let json = Self.detailJSON(music: """
        {"genre":"POP","with_lyrics":true,"vocal_gender":"M","status":"FAILED","music_path":"\(Constants.memberId)/old.mp3"}
        """)
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(json, for: $0) }

        let detail = try await sut.fetchAlbum(albumId: Constants.albumId)

        XCTAssertEqual(detail.musicUrl?.absoluteString, "\(Constants.storagePublicPrefix)/music/\(Constants.memberId)/old.mp3")
        XCTAssertEqual(detail.musicStatus, .failed)
        XCTAssertFalse(detail.isMusicGenerationFailed)
    }

    // 가사 없는 재즈 -> 재즈 장르로 표시
    func test_fetchAlbum_jazzNoVocal_mapsToJazz() async throws {
        let json = Self.detailJSON(music: """
        {"genre":"JAZZ_NO_VOCAL","with_lyrics":false,"vocal_gender":"N","status":"COMPLETED","music_path":"\(Constants.memberId)/song.mp3"}
        """)
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(json, for: $0) }

        let detail = try await sut.fetchAlbum(albumId: Constants.albumId)

        XCTAssertEqual(detail.genre, .jazz)
        XCTAssertNil(detail.vocalGender)
    }

    // 음악 정보 없음 -> 재생 URL·장르 없음
    func test_fetchAlbum_withoutMusic_hasNoMusicInfo() async throws {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(Self.detailJSON(music: "null"), for: $0) }

        let detail = try await sut.fetchAlbum(albumId: Constants.albumId)

        XCTAssertNil(detail.musicUrl)
        XCTAssertNil(detail.genre)
        XCTAssertFalse(detail.withLyrics)
    }

    // 재생성 중 -> 이전 음악이 남아 있어도 재생 URL 없이 생성 중으로 처리
    func test_fetchAlbum_regeneratingMusic_hasNoMusicUrl() async throws {
        let json = Self.detailJSON(music: """
        {"genre":"LO_FI","with_lyrics":false,"vocal_gender":"N","status":"CREATING","music_path":"member/previous.mp3"}
        """)
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(json, for: $0) }

        let detail = try await sut.fetchAlbum(albumId: Constants.albumId)

        XCTAssertNil(detail.musicUrl)
        XCTAssertEqual(detail.musicStatus, .creating)
    }

    // 조회 결과 없음(삭제됨·본인 앨범 아님) -> albumNotFound
    func test_fetchAlbum_notFound_throwsAlbumNotFound() async {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(Self.notFoundJSON, statusCode: 406, for: $0) }

        do {
            _ = try await sut.fetchAlbum(albumId: Constants.albumId)
            XCTFail("에러가 throw되어야 합니다")
        } catch {
            guard case AlbumError.albumNotFound = error else {
                return XCTFail("albumNotFound여야 합니다: \(error)")
            }
        }
    }

    // 서버 오류 -> 삭제된 앨범으로 취급하지 않음
    func test_fetchAlbum_serverError_isNotAlbumNotFound() async {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(Self.errorJSON, statusCode: 500, for: $0) }

        do {
            _ = try await sut.fetchAlbum(albumId: Constants.albumId)
            XCTFail("에러가 throw되어야 합니다")
        } catch {
            if case AlbumError.albumNotFound = error {
                XCTFail("서버 오류를 삭제된 앨범으로 처리하면 안 됩니다")
            }
        }
    }

    // MARK: - updateAlbum

    // 사진 미변경 -> 앨범 정보만 수정, 저장소 요청 없음
    func test_updateAlbum_withoutPhoto_updatesFieldsOnly() async throws {
        SupabaseStubURLProtocol.handler = { request in
            if request.httpMethod == "PATCH" {
                return SupabaseStub.response(#"{"id":42}"#, for: request)
            }
            throw URLError(.badServerResponse)
        }

        try await sut.updateAlbum(albumId: String(Constants.albumId), request: Self.makeUpdateRequest(photoData: nil))

        let requests = SupabaseStubURLProtocol.capturedRequests
        XCTAssertEqual(requests.count, 1)
        let patch = try XCTUnwrap(requests.first)
        XCTAssertEqual(patch.url?.path, Path.album)
        XCTAssertEqual(SupabaseStub.queryValue("id", in: patch), "eq.\(Constants.albumId)")

        let body = try SupabaseStub.jsonBody(of: patch)
        XCTAssertEqual(body["title"] as? String, "오사카의 밤")
        XCTAssertEqual(body["region"] as? String, "일본 오사카")
        XCTAssertEqual(body["comment"] as? String, "즐거운 여행")
        XCTAssertNotNil(body["travel_start_date"] as? String)
        XCTAssertNotNil(body["travel_end_date"] as? String)
        XCTAssertNil(body["cover_image_path"])
    }

    // 사진 변경 -> 본인 폴더에 새 커버 업로드, 경로 변경 후 이전 커버 삭제
    func test_updateAlbum_withPhoto_replacesCover() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        let oldCoverPath = "\(Constants.memberId)/old.jpg"
        SupabaseStubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            switch (request.httpMethod, path) {
            case ("GET", Path.album):
                return SupabaseStub.response(#"{"cover_image_path":"\#(oldCoverPath)"}"#, for: request)
            case ("POST", _) where path.hasPrefix(Path.coversObjectPrefix):
                return SupabaseStub.response(#"{"Key":"covers/new.jpg","Id":"1"}"#, for: request)
            case ("PATCH", Path.album):
                return SupabaseStub.response(#"{"id":42}"#, for: request)
            case ("DELETE", Path.removeCovers):
                return SupabaseStub.response("[]", for: request)
            default:
                throw URLError(.badServerResponse)
            }
        }

        try await sut.updateAlbum(
            albumId: String(Constants.albumId),
            request: Self.makeUpdateRequest(photoData: Data([0x01, 0x02]))
        )

        let requests = SupabaseStubURLProtocol.capturedRequests
        let upload = try XCTUnwrap(requests.first { $0.httpMethod == "POST" })
        let uploadedPath = String(try XCTUnwrap(upload.url?.path.dropFirst(Path.coversObjectPrefix.count)))
        XCTAssertTrue(uploadedPath.hasPrefix("\(Constants.memberId)/"))
        XCTAssertTrue(uploadedPath.hasSuffix(".jpg"))

        let patch = try XCTUnwrap(requests.first { $0.httpMethod == "PATCH" })
        XCTAssertEqual(try SupabaseStub.jsonBody(of: patch)["cover_image_path"] as? String, uploadedPath)

        let remove = try XCTUnwrap(requests.first { $0.httpMethod == "DELETE" })
        XCTAssertEqual(try SupabaseStub.removedPaths(of: remove), [oldCoverPath])
    }

    // 정보 변경 실패 -> 새로 올린 커버 정리 후 throw
    func test_updateAlbum_updateFails_removesUploadedCover() async throws {
        try await SupabaseStub.signIn(client, memberId: Constants.memberId)
        SupabaseStubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            switch (request.httpMethod, path) {
            case ("GET", Path.album):
                return SupabaseStub.response(#"{"cover_image_path":"old.jpg"}"#, for: request)
            case ("POST", _) where path.hasPrefix(Path.coversObjectPrefix):
                return SupabaseStub.response(#"{"Key":"covers/new.jpg","Id":"1"}"#, for: request)
            case ("PATCH", Path.album):
                return SupabaseStub.response(Self.errorJSON, statusCode: 500, for: request)
            case ("DELETE", Path.removeCovers):
                return SupabaseStub.response("[]", for: request)
            default:
                throw URLError(.badServerResponse)
            }
        }

        do {
            try await sut.updateAlbum(
                albumId: String(Constants.albumId),
                request: Self.makeUpdateRequest(photoData: Data([0x01]))
            )
            XCTFail("에러가 throw되어야 합니다")
        } catch {}

        let requests = SupabaseStubURLProtocol.capturedRequests
        let upload = try XCTUnwrap(requests.first { $0.httpMethod == "POST" })
        let uploadedPath = String(try XCTUnwrap(upload.url?.path.dropFirst(Path.coversObjectPrefix.count)))
        let remove = try XCTUnwrap(requests.first { $0.httpMethod == "DELETE" })
        XCTAssertEqual(try SupabaseStub.removedPaths(of: remove), [uploadedPath])
    }

    // 음악 재생성 선택 -> 앨범 정보 변경 후 선택한 장르·보컬로 음악 생성 요청
    func test_updateAlbum_regenerateMusic_updatesThenRequestsMusic() async throws {
        SupabaseStubURLProtocol.handler = { request in
            switch (request.httpMethod, request.url?.path) {
            case ("PATCH", Path.album):
                return SupabaseStub.response(#"{"id":42}"#, for: request)
            case ("POST", Path.generateMusic):
                return SupabaseStub.response(#"{"albumId":42}"#, statusCode: 202, for: request)
            default:
                throw URLError(.badServerResponse)
            }
        }

        try await sut.updateAlbum(
            albumId: String(Constants.albumId),
            request: Self.makeUpdateRequest(photoData: nil, regenerateMusic: true)
        )

        let requests = SupabaseStubURLProtocol.capturedRequests
        XCTAssertEqual(requests.map(\.httpMethod), ["PATCH", "POST"])
        let musicBody = try SupabaseStub.jsonBody(of: requests[1])
        XCTAssertEqual(musicBody["albumId"] as? Int, Constants.albumId)
        XCTAssertEqual(musicBody["genre"] as? String, "K_POP")
        XCTAssertEqual(musicBody["vocalGender"] as? String, "F")
    }

    // 이미 생성 중이라 재생성 요청 거절(409) -> throw (앨범 정보 변경은 이미 반영)
    func test_updateAlbum_regenerateConflict_throwsAfterUpdate() async throws {
        SupabaseStubURLProtocol.handler = { request in
            switch (request.httpMethod, request.url?.path) {
            case ("PATCH", Path.album):
                return SupabaseStub.response(#"{"id":42}"#, for: request)
            case ("POST", Path.generateMusic):
                return SupabaseStub.response(#"{"error":"Music is already being created"}"#, statusCode: 409, for: request)
            default:
                throw URLError(.badServerResponse)
            }
        }

        do {
            try await sut.updateAlbum(
                albumId: String(Constants.albumId),
                request: Self.makeUpdateRequest(photoData: nil, regenerateMusic: true)
            )
            XCTFail("에러가 throw되어야 합니다")
        } catch {}

        XCTAssertEqual(SupabaseStubURLProtocol.capturedRequests.first?.httpMethod, "PATCH")
    }

    // 본인 앨범이 아니어서 변경된 행이 없음 -> throw
    func test_updateAlbum_noRowUpdated_throws() async {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(Self.notFoundJSON, statusCode: 406, for: $0) }

        do {
            try await sut.updateAlbum(albumId: String(Constants.albumId), request: Self.makeUpdateRequest(photoData: nil))
            XCTFail("에러가 throw되어야 합니다")
        } catch {}
    }

    // MARK: - deleteAlbum

    // 앨범 삭제 후 커버·기록 이미지·음악 파일 정리
    func test_deleteAlbum_deletesRowAndRemovesFiles() async throws {
        let filesJSON = """
        {"cover_image_path":"\(Constants.memberId)/cover.jpg",
         "album_music":{"music_path":"\(Constants.memberId)/song.mp3"},
         "album_log":[
           {"album_log_image":[{"image_path":"\(Constants.memberId)/log1.jpg"},{"image_path":"\(Constants.memberId)/log2.jpg"}]},
           {"album_log_image":[{"image_path":"\(Constants.memberId)/log3.jpg"}]}
         ]}
        """
        SupabaseStubURLProtocol.handler = { request in
            switch (request.httpMethod, request.url?.path ?? "") {
            case ("GET", Path.album):
                return SupabaseStub.response(filesJSON, for: request)
            case ("DELETE", Path.album):
                return SupabaseStub.response(#"{"id":42}"#, for: request)
            case ("DELETE", _):
                return SupabaseStub.response("[]", for: request)
            default:
                throw URLError(.badServerResponse)
            }
        }

        try await sut.deleteAlbum(albumId: String(Constants.albumId))

        let requests = SupabaseStubURLProtocol.capturedRequests
        let deleteRow = try XCTUnwrap(requests.first { $0.httpMethod == "DELETE" && $0.url?.path == Path.album })
        XCTAssertEqual(SupabaseStub.queryValue("id", in: deleteRow), "eq.\(Constants.albumId)")

        let removals = try Dictionary(
            uniqueKeysWithValues: requests
                .filter { $0.httpMethod == "DELETE" && $0.url?.path != Path.album }
                .map { (try XCTUnwrap($0.url?.path), try SupabaseStub.removedPaths(of: $0)) }
        )
        XCTAssertEqual(removals[Path.removeCovers], ["\(Constants.memberId)/cover.jpg"])
        XCTAssertEqual(removals[Path.removeLogImages], [
            "\(Constants.memberId)/log1.jpg", "\(Constants.memberId)/log2.jpg", "\(Constants.memberId)/log3.jpg"
        ])
        XCTAssertEqual(removals[Path.removeMusic], ["\(Constants.memberId)/song.mp3"])
    }

    // 기록 이미지·음악이 없으면 커버만 정리
    func test_deleteAlbum_withoutLogsAndMusic_removesCoverOnly() async throws {
        let filesJSON = #"{"cover_image_path":"cover.jpg","album_music":null,"album_log":[]}"#
        SupabaseStubURLProtocol.handler = { request in
            switch (request.httpMethod, request.url?.path ?? "") {
            case ("GET", Path.album):
                return SupabaseStub.response(filesJSON, for: request)
            case ("DELETE", _):
                return SupabaseStub.response(request.url?.path == Path.album ? #"{"id":42}"# : "[]", for: request)
            default:
                throw URLError(.badServerResponse)
            }
        }

        try await sut.deleteAlbum(albumId: String(Constants.albumId))

        let storagePaths = SupabaseStubURLProtocol.capturedRequests
            .filter { $0.httpMethod == "DELETE" && $0.url?.path != Path.album }
            .compactMap { $0.url?.path }
        XCTAssertEqual(storagePaths, [Path.removeCovers])
    }

    // 앨범 삭제 실패 -> throw, 파일 정리 안 함
    func test_deleteAlbum_deleteFails_throwsWithoutRemovingFiles() async throws {
        SupabaseStubURLProtocol.handler = { request in
            switch (request.httpMethod, request.url?.path ?? "") {
            case ("GET", Path.album):
                return SupabaseStub.response(#"{"cover_image_path":"cover.jpg","album_music":null,"album_log":[]}"#, for: request)
            default:
                return SupabaseStub.response(Self.errorJSON, statusCode: 500, for: request)
            }
        }

        do {
            try await sut.deleteAlbum(albumId: String(Constants.albumId))
            XCTFail("에러가 throw되어야 합니다")
        } catch {}

        let storageRequests = SupabaseStubURLProtocol.capturedRequests.filter {
            $0.url?.path.hasPrefix("/storage") == true
        }
        XCTAssertTrue(storageRequests.isEmpty)
    }

    // 파일 정리 실패 -> 앨범 삭제는 성공 처리
    func test_deleteAlbum_fileRemovalFails_stillSucceeds() async throws {
        SupabaseStubURLProtocol.handler = { request in
            switch (request.httpMethod, request.url?.path ?? "") {
            case ("GET", Path.album):
                return SupabaseStub.response(#"{"cover_image_path":"cover.jpg","album_music":null,"album_log":[]}"#, for: request)
            case ("DELETE", Path.album):
                return SupabaseStub.response(#"{"id":42}"#, for: request)
            default:
                return SupabaseStub.response(Self.errorJSON, statusCode: 500, for: request)
            }
        }

        try await sut.deleteAlbum(albumId: String(Constants.albumId))
    }

    // MARK: - reportMusic

    // 앨범 id와 사유별 서버 값 전달
    func test_reportMusic_sendsAlbumIdAndReason() async throws {
        let cases: [(reason: ReportReason, serverValue: String)] = [
            (.inappropriateLyrics, "INAPPROPRIATE_LYRICS"),
            (.copyrightViolation, "COPYRIGHT"),
            (.etc, "ETC")
        ]
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(#"{"reported":true}"#, for: $0) }

        for testCase in cases {
            try await sut.reportMusic(albumId: Constants.albumId, reason: testCase.reason)

            let request = try XCTUnwrap(SupabaseStubURLProtocol.capturedRequests.last)
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, Path.reportMusic)
            let body = try SupabaseStub.jsonBody(of: request)
            XCTAssertEqual(body["albumId"] as? Int, Constants.albumId)
            XCTAssertEqual(body["reason"] as? String, testCase.serverValue)
        }
        XCTAssertEqual(SupabaseStubURLProtocol.capturedRequests.count, cases.count)
    }

    // 서버 거절(신고할 음악 없음)·서버 오류·네트워크 오류 -> 에러
    func test_reportMusic_failure_throws() async {
        let handlers: [(name: String, handler: (URLRequest) throws -> (HTTPURLResponse, Data))] = [
            ("신고할 음악 없음", { SupabaseStub.response(Self.errorJSON, statusCode: 404, for: $0) }),
            ("서버 오류", { SupabaseStub.response(Self.errorJSON, statusCode: 500, for: $0) }),
            ("네트워크 오류", { _ in throw URLError(.notConnectedToInternet) })
        ]

        for (name, handler) in handlers {
            SupabaseStubURLProtocol.handler = handler
            do {
                try await sut.reportMusic(albumId: Constants.albumId, reason: .etc)
                XCTFail("에러가 throw되어야 합니다: \(name)")
            } catch {}
        }
    }

    // MARK: - Helpers

    private static let errorJSON = #"{"message":"server error"}"#
    // DB 제약 위반으로 요청이 거절된 응답 (오류 코드 포함)
    private static let rejectedJSON =
        #"{"code":"23514","message":"new row violates check constraint","details":null,"hint":null}"#
    private static let notFoundJSON =
        #"{"code":"PGRST116","message":"JSON object requested, multiple (or no) rows returned","details":null,"hint":null}"#

    private static func cardJSON(id: Int) -> String {
        """
        {"id":\(id),"title":"앨범\(id)","region":"서울","travel_start_date":"2026-01-01","travel_end_date":"2026-01-02",
         "cover_image_path":"cover\(id).jpg","log_image_count":0,"preview_log_image_paths":[]}
        """
    }

    private static func detailJSON(music: String) -> String {
        """
        {"title":"오사카의 밤","cover_image_path":"\(Constants.memberId)/cover.jpg","region":"일본 오사카",
         "travel_start_date":"2026-01-12","travel_end_date":"2026-01-15","comment":"즐거운 여행","album_music":\(music)}
        """
    }

    private static func makeCreateRequest(
        lyricsOption: LyricsOption = .include,
        vocalGender: VocalGender? = .female,
        genre: AlbumGenre = .kPop
    ) -> AlbumCreateRequest {
        AlbumCreateRequest(
            photoData: Data([0x01, 0x02]),
            location: "일본 오사카",
            startDate: Date(timeIntervalSince1970: 0),
            endDate: Date(timeIntervalSince1970: 86400),
            lyricsOption: lyricsOption,
            vocalGender: vocalGender,
            genre: genre,
            comment: "즐거운 여행"
        )
    }

    // 앨범 생성 단계별 응답 (단계별로 실패 응답을 바꿔 끼울 수 있음)
    private static func createHandler(
        upload: @escaping (URLRequest) throws -> (HTTPURLResponse, Data) = {
            SupabaseStub.response(#"{"Key":"covers/new.jpg","Id":"1"}"#, for: $0)
        },
        insert: @escaping (URLRequest) throws -> (HTTPURLResponse, Data) = {
            SupabaseStub.response(#"{"id":42}"#, statusCode: 201, for: $0)
        },
        generateMusic: @escaping (URLRequest) throws -> (HTTPURLResponse, Data) = {
            SupabaseStub.response(#"{"albumId":42}"#, statusCode: 202, for: $0)
        },
        deleteAlbum: @escaping (URLRequest) throws -> (HTTPURLResponse, Data) = {
            SupabaseStub.response("", statusCode: 204, for: $0)
        }
    ) -> (URLRequest) throws -> (HTTPURLResponse, Data) {
        { request in
            let path = request.url?.path ?? ""
            switch (request.httpMethod, path) {
            case ("POST", _) where path.hasPrefix(Path.coversObjectPrefix):
                return try upload(request)
            case ("POST", Path.album):
                return try insert(request)
            case ("POST", Path.generateMusic):
                return try generateMusic(request)
            case ("DELETE", Path.album):
                return try deleteAlbum(request)
            case ("DELETE", Path.removeCovers):
                return SupabaseStub.response("[]", for: request)
            default:
                throw URLError(.badServerResponse)
            }
        }
    }

    // createAlbum이 지정한 AlbumError로 실패하는지 확인
    private static func assertCreateAlbumThrows(
        _ sut: AlbumService,
        _ expected: AlbumError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await sut.createAlbum(request: makeCreateRequest())
            XCTFail("에러가 throw되어야 합니다", file: file, line: line)
        } catch let error as AlbumError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("AlbumError가 아닌 에러: \(error)", file: file, line: line)
        }
    }

    private static func makeUpdateRequest(photoData: Data?, regenerateMusic: Bool = false) -> AlbumUpdateRequest {
        AlbumUpdateRequest(
            photoData: photoData,
            title: "오사카의 밤",
            location: "일본 오사카",
            startDate: Date(timeIntervalSince1970: 0),
            endDate: Date(timeIntervalSince1970: 86400),
            lyricsOption: .include,
            vocalGender: .female,
            genre: .kPop,
            regenerateMusic: regenerateMusic,
            comment: "즐거운 여행"
        )
    }
}
