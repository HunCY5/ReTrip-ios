//
//  MakeAlbumModel.swift
//  VibeTrip
//
//  Created by CHOI on 3/23/26.
//

import Foundation

// 앨범 생성 플로우의 단계 전환 상태
enum AlbumCreationStep: Hashable {
    case requiredInput
    case optionalInput
    case loading
}

// 가사 포함 여부로 분기
enum LyricsOption: String, CaseIterable, Identifiable {
    case include
    case exclude

    var id: String { rawValue }

    var title: String {
        switch self {
        case .include:
            return "가사 포함"
        case .exclude:
            return "가사 미포함"
        }
    }

    var defaultGenreTitle: String {
        switch self {
        case .include:
            return "Pop"
        case .exclude:
            return "Lofi"
        }
    }
}

// 가사 포함: 보컬 성별 선택
enum VocalGender: String, CaseIterable, Identifiable {
    case male
    case female

    var id: String { rawValue }

    var title: String {
        switch self {
        case .male:
            return "남성 보컬"
        case .female:
            return "여성 보컬"
        }
    }
}

// 선택 입력 단계: 장르목록
enum AlbumGenre: String, CaseIterable, Identifiable {
    case pop = "Pop"
    case kPop = "K-Pop"
    case jPop = "J-Pop"
    case rnb = "R&B"
    case rock = "Rock"
    case acoustic = "Acoustic"
    case indie = "Indie"
    case ballad = "Ballad"
    case jazz = "Jazz"
    case loFi = "Lofi"
    case ambient = "Ambient"
    case cinematic = "Cinematic"
    case newAge = "New Age"
    case chillout = "Chillout"
    case bossaNova = "Bossa Nova"
    case tropicalHouse = "Tropical House"
    case deepHouse = "Deep House"

    var id: String { rawValue }

    // 장르(가사 포함)
    static var vocalGenres: [AlbumGenre] {
        [
            .pop,
            .kPop,
            .jPop,
            .acoustic,
            .ballad,
            .indie,
            .rock,
            .jazz,
            .rnb
        ]
    }

    // 장르(가사 포함X)
    static var instrumentalGenres: [AlbumGenre] {
        [
            .loFi,
            .ambient,
            .cinematic,
            .newAge,
            .jazz,
            .bossaNova,
            .tropicalHouse,
            .deepHouse,
            .chillout
        ]
    }
}

// 장르 설명 모달 텍스트
struct GenreDescriptionModel: Identifiable, Equatable {
    let genre: AlbumGenre
    let description: String

    var id: String { genre.rawValue }
}

// 입력 상태 모델
struct MakeAlbumModel: Equatable {
    var travelDestination: String = ""
    var startDate: Date?
    var endDate: Date?
    var lyricsOption: LyricsOption = .exclude
    var vocalGender: VocalGender?
    var selectedGenre: AlbumGenre?
    var albumCommentary: String = ""

    // 여행기간 텍스트
    var formattedTravelDateRange: String {
        guard let startDate, let endDate else {
            return ""
        }

        return "\(startDate.albumDateString) - \(endDate.albumDateString)"
    }
}

// MARK: - MakeAlbumRetrySource

// 음악 생성에 실패한 앨범으로 앨범 만들기를 다시 시작할 때 채울 정보
struct MakeAlbumRetrySource {
    let albumId: Int
    let detail: AlbumDetail
}

extension Date {

    // 화면 표시용 포맷
    var albumDateString: String {
        Self.albumDateFormatter.string(from: self)
    }

    private static let albumDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy년 M월 d일"
        return formatter
    }()
}
