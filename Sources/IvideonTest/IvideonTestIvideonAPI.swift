import UIKit
import AVFoundation
import CoreMedia
import Starscream
import VideoToolbox
import CoreVideo
import AudioToolbox


// Локальный анализ декодированных кадров: кадры не отправляются на сторонние сервисы.
private final class MotionDetector {
    private var session: VTDecompressionSession?
    private var previous: [UInt8]?
    private var lastMotionAt = Date.distantPast
    private var isMotion = false
    private let onMotionChange: (Bool) -> Void

    init?(formatDescription: CMFormatDescription, onMotionChange: @escaping (Bool) -> Void) {
        self.onMotionChange = onMotionChange
        var callback = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: motionDecompressionOutputCallback,
            decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        let status = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: formatDescription,
            decoderSpecification: nil,
            imageBufferAttributes: attributes as CFDictionary,
            outputCallback: &callback,
            decompressionSessionOut: &session
        )
        guard status == noErr, session != nil else { return nil }
    }

    func submit(_ sampleBuffer: CMSampleBuffer) {
        guard let session = session else { return }
        var flags = VTDecodeInfoFlags()
        _ = VTDecompressionSessionDecodeFrame(
            session,
            sampleBuffer: sampleBuffer,
            flags: [],
            frameRefcon: nil,
            infoFlagsOut: &flags
        )
    }

    fileprivate func consume(_ pixelBuffer: CVPixelBuffer) {
        guard CVPixelBufferGetPixelFormatType(pixelBuffer) == kCVPixelFormatType_32BGRA else { return }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let stride = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let gridWidth = 32
        let gridHeight = 18
        var current = [UInt8](repeating: 0, count: gridWidth * gridHeight)

        for gy in 0..<gridHeight {
            let y = min(height - 1, (gy * height) / gridHeight)
            for gx in 0..<gridWidth {
                let x = min(width - 1, (gx * width) / gridWidth)
                let offset = y * stride + x * 4
                // Приближённая яркость по каналам B, G, R.
                current[gy * gridWidth + gx] = UInt8((UInt16(bytes[offset]) * 29 +
                    UInt16(bytes[offset + 1]) * 150 + UInt16(bytes[offset + 2]) * 77) >> 8)
            }
        }

        if let previous = previous {
            var changed = 0
            var totalDifference = 0
            for index in current.indices {
                let difference = abs(Int(current[index]) - Int(previous[index]))
                if difference > 22 { changed += 1 }
                totalDifference += difference
            }
            let average = totalDifference / current.count
            let motionDetected = changed >= 8 && average >= 3
            let now = Date()
            if motionDetected { lastMotionAt = now }
            let nextMotion = motionDetected || now.timeIntervalSince(lastMotionAt) < 1.8
            if nextMotion != isMotion {
                isMotion = nextMotion
                DispatchQueue.main.async { [onMotionChange] in onMotionChange(nextMotion) }
            }
        }
        previous = current
    }

    deinit {
        if let session = session {
            VTDecompressionSessionInvalidate(session)
        }
    }
}

private func motionDecompressionOutputCallback(
    _ decompressionOutputRefCon: UnsafeMutableRawPointer?,
    _ sourceFrameRefCon: UnsafeMutableRawPointer?,
    _ status: OSStatus,
    _ infoFlags: VTDecodeInfoFlags,
    _ imageBuffer: CVImageBuffer?,
    _ presentationTimeStamp: CMTime,
    _ presentationDuration: CMTime
) {
    guard status == noErr, let refCon = decompressionOutputRefCon,
          let imageBuffer = imageBuffer else { return }
    let detector = Unmanaged<MotionDetector>.fromOpaque(refCon).takeUnretainedValue()
    detector.consume(imageBuffer)
}

final class IvideonAPI {
    static let shared = IvideonAPI()
    private let base = URL(string: "https://openapi-alpha-eu01.ivideon.com")!
    private let cameraID = "100-y4iXBgzCDn0C8Jv08JcXDr:0"
    private let session: URLSession
    private var cachedToken: String?

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        session = URLSession(configuration: config)
    }

    func liveStreamURL(videoCodec: String = "h264", completion: @escaping (Result<URL, Error>) -> Void) {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "IvideonAPIKey") as? String,
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(.failure(error("Не задан ключ Ivideon. Проверьте Secret IVIDEON_API_KEY в GitHub.")))
            return
        }
        if let token = cachedToken {
            requestLiveURL(token: token, videoCodec: videoCodec) { [weak self] result in
                if case .failure = result { self?.cachedToken = nil }
                completion(result)
            }
        } else {
            cloneAccessToken(apiKey: key) { [weak self] result in
                switch result {
                case .success(let token):
                    self?.cachedToken = token
                    self?.requestLiveURL(token: token, videoCodec: videoCodec, completion: completion)
                case .failure(let failure): completion(.failure(failure))
                }
            }
        }
    }

    private func cloneAccessToken(apiKey: String, completion: @escaping (Result<String, Error>) -> Void) {
        var request = URLRequest(url: base.appendingPathComponent("api_keys").queryURL("op", "FIND"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        session.dataTask(with: request) { [weak self] data, response, networkError in
            if let networkError = networkError { completion(.failure(networkError)); return }
            guard let self = self, let data = data,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                completion(.failure(self?.apiError(data: data, response: response, label: "APIKey FIND") ?? NSError(domain: "Ivideon", code: 11)))
                return
            }
            do {
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let items = (json?["result"] as? [String: Any])?["items"] as? [[String: Any]]
                guard let keyID = items?.compactMap({ $0["id"] as? String }).first else {
                    throw self.error("Ivideon не вернул идентификатор API-ключа")
                }
                self.cloneKey(id: keyID, apiKey: apiKey, completion: completion)
            } catch { completion(.failure(error)) }
        }.resume()
    }

    private func cloneKey(id: String, apiKey: String, completion: @escaping (Result<String, Error>) -> Void) {
        var request = URLRequest(url: base.appendingPathComponent("api_keys").appendingPathComponent(id).queryURL("op", "CLONE"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        session.dataTask(with: request) { [weak self] data, response, networkError in
            if let networkError = networkError { completion(.failure(networkError)); return }
            guard let self = self, let data = data,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                completion(.failure(self?.apiError(data: data, response: response, label: "APIKey CLONE") ?? NSError(domain: "Ivideon", code: 12)))
                return
            }
            do {
                let json = try JSONSerialization.jsonObject(with: data)
                guard let token = self.findToken(in: json) else { throw self.error("Ivideon не вернул временный токен") }
                completion(.success(token))
            } catch { completion(.failure(error)) }
        }.resume()
    }

    private func findToken(in value: Any) -> String? {
        if let object = value as? [String: Any] {
            for key in ["access_token", "token", "id"] {
                if let candidate = object[key] as? String, candidate.hasPrefix("xtok-") { return candidate }
            }
            for child in object.values { if let found = findToken(in: child) { return found } }
        } else if let array = value as? [Any] {
            for child in array { if let found = findToken(in: child) { return found } }
        }
        return nil
    }

    private func requestLiveURL(token: String, videoCodec: String, completion: @escaping (Result<URL, Error>) -> Void) {
        var components = URLComponents(url: base.appendingPathComponent("cameras").appendingPathComponent(cameraID).appendingPathComponent("live_stream"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "op", value: "GET"),
            URLQueryItem(name: "access_token", value: token),
            URLQueryItem(name: "q", value: "2"),
            URLQueryItem(name: "video_codecs", value: videoCodec),
            URLQueryItem(name: "audio_codecs", value: "aac,mp3,pcma,pcmu"),
            URLQueryItem(name: "format", value: "ws-fmp4")
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        session.dataTask(with: request) { [weak self] data, response, networkError in
            if let networkError = networkError { completion(.failure(networkError)); return }
            guard let self = self, let data = data, let http = response as? HTTPURLResponse else {
                completion(.failure(self?.error("Пустой ответ Ivideon") ?? NSError(domain: "Ivideon", code: 13)))
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                completion(.failure(self.apiError(data: data, response: response, label: "live_stream")))
                return
            }
            do {
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                if let success = json?["success"] as? Bool, !success {
                    throw self.error(json?["message"] as? String ?? "Ivideon не создал поток")
                }
                guard let result = json?["result"] as? [String: Any],
                      let rawURL = result["url"] as? String,
                      let url = URL(string: rawURL), url.scheme?.lowercased() == "wss" else {
                    throw self.error("Ivideon не вернул WebSocket-адрес видеопотока")
                }
                completion(.success(url))
            } catch { completion(.failure(error)) }
        }.resume()
    }

    private func apiError(data: Data?, response: URLResponse?, label: String) -> Error {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        var message = "Ivideon \(label), HTTP \(status)"
        if let data = data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let detail = json["message"] as? String { message += ": " + detail }
        return error(message)
    }

    private func error(_ message: String) -> Error {
        NSError(domain: "Ivideon", code: 10, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private extension URL {
    func queryURL(_ name: String, _ value: String) -> URL {
        var parts = URLComponents(url: self, resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: name, value: value)]
        return parts.url!
    }
}

private struct MP4Box {
    let type: String
    let start: Int
    let size: Int
    let header: Int
    var payload: Int { start + header }
    var end: Int { start + size }
}

private struct VideoSample {
    let bytes: Data
    let duration: UInt32
    let compositionOffset: Int64
    let isSync: Bool
}

private final class IvideonMP4Decoder {
    private(set) var formatDescription: CMFormatDescription?
    private(set) var timescale: Int32 = 90000
    private(set) var trackID: UInt32 = 0

    func configure(initSegment: Data) throws {
        guard let avcC = findBox(type: "avcC", in: initSegment),
              let mdhd = findBox(type: "mdhd", in: initSegment),
              let tkhd = findBox(type: "tkhd", in: initSegment) else {
            throw failure("В init-сегменте нет avcC/mdhd/tkhd")
        }
        let mdhdVersion = byte(initSegment, mdhd.payload)
        let scaleOffset = mdhd.payload + (mdhdVersion == 1 ? 20 : 12)
        guard let scale = uint32(initSegment, scaleOffset), scale > 0 else {
            throw failure("Не удалось прочитать timescale")
        }
        timescale = Int32(min(scale, UInt32(Int32.max)))
        let tkhdVersion = byte(initSegment, tkhd.payload)
        let idOffset = tkhd.payload + (tkhdVersion == 1 ? 20 : 12)
        guard let id = uint32(initSegment, idOffset) else { throw failure("Не найден track ID") }
        trackID = id

        let record = initSegment.subdata(in: avcC.payload..<avcC.end)
        guard record.count > 7 else { throw failure("Некорректный AVCDecoderConfigurationRecord") }
        var cursor = 6
        let spsCount = Int(record[5] & 0x1f)
        var sets: [Data] = []
        for _ in 0..<spsCount {
            guard let length = uint16(record, cursor), length > 0 else { throw failure("Некорректный SPS") }
            cursor += 2
            guard cursor + Int(length) <= record.count else { throw failure("Обрезан SPS") }
            sets.append(record.subdata(in: cursor..<(cursor + Int(length))))
            cursor += Int(length)
        }
        guard cursor < record.count else { throw failure("В init-сегменте нет PPS") }
        let ppsCount = Int(record[cursor]); cursor += 1
        for _ in 0..<ppsCount {
            guard let length = uint16(record, cursor), length > 0 else { throw failure("Некорректный PPS") }
            cursor += 2
            guard cursor + Int(length) <= record.count else { throw failure("Обрезан PPS") }
            sets.append(record.subdata(in: cursor..<(cursor + Int(length))))
            cursor += Int(length)
        }
        guard sets.count >= 2 else { throw failure("Не найдены SPS/PPS для H.264") }
        var description: CMFormatDescription?
        let sizes = sets.map { $0.count }
        func withPointers(_ index: Int, _ pointers: [UnsafePointer<UInt8>]) -> OSStatus {
            if index == sets.count {
                return pointers.withUnsafeBufferPointer { pointerBuffer in
                    sizes.withUnsafeBufferPointer { sizeBuffer in
                        CMVideoFormatDescriptionCreateFromH264ParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: sets.count,
                            parameterSetPointers: pointerBuffer.baseAddress!,
                            parameterSetSizes: sizeBuffer.baseAddress!,
                            nalUnitHeaderLength: 4,
                            formatDescriptionOut: &description
                        )
                    }
                }
            }
            return sets[index].withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return -1 }
                return withPointers(index + 1, pointers + [base.assumingMemoryBound(to: UInt8.self)])
            }
        }
        let status = withPointers(0, [])
        guard status == noErr, let desc = description else { throw failure("H.264 format description: \(status)") }
        formatDescription = desc
    }

    func samples(from fragment: Data) throws -> (UInt64, [VideoSample])? {
        let top = boxes(in: fragment, range: 0..<fragment.count)
        guard let moof = top.first(where: { $0.type == "moof" }),
              let mdat = top.first(where: { $0.type == "mdat" }) else {
            throw failure("Фрагмент не содержит moof/mdat")
        }
        let trafs = boxes(in: fragment, range: moof.payload..<moof.end)
        guard let traf = trafs.first(where: { $0.type == "traf" }) else { throw failure("Нет traf") }
        let children = boxes(in: fragment, range: traf.payload..<traf.end)
        guard let tfhd = children.first(where: { $0.type == "tfhd" }),
              let fragmentTrackID = uint32(fragment, tfhd.payload + 4),
              let tfdt = children.first(where: { $0.type == "tfdt" }),
              let trun = children.first(where: { $0.type == "trun" }) else {
            throw failure("Нет tfhd/tfdt/trun")
        }
        if fragmentTrackID != trackID { return nil } // Ignore audio track fragments.
        let version = byte(fragment, tfdt.payload)
        let decodeTime: UInt64
        if version == 1 {
            guard let value = uint64(fragment, tfdt.payload + 4) else { throw failure("Некорректный tfdt") }
            decodeTime = value
        } else {
            guard let value = uint32(fragment, tfdt.payload + 4) else { throw failure("Некорректный tfdt") }
            decodeTime = UInt64(value)
        }
        let trunVersion = byte(fragment, trun.payload)
        let flags = (UInt32(byte(fragment, trun.payload + 1)) << 16) |
                    (UInt32(byte(fragment, trun.payload + 2)) << 8) |
                    UInt32(byte(fragment, trun.payload + 3))
        guard let count = uint32(fragment, trun.payload + 4), count > 0, count < 10000 else {
            throw failure("Некорректный sample_count")
        }
        var cursor = trun.payload + 8
        if flags & 0x000001 != 0 { cursor += 4 }
        var firstFlags: UInt32?
        if flags & 0x000004 != 0 {
            firstFlags = uint32(fragment, cursor)
            cursor += 4
        }
        var samples: [VideoSample] = []
        var totalSize = 0
        for index in 0..<Int(count) {
            var duration: UInt32 = 3000
            var size: UInt32 = 0
            var sampleFlags: UInt32 = index == 0 ? (firstFlags ?? 0) : 0
            var composition: Int64 = 0
            if flags & 0x000100 != 0 {
                guard let value = uint32(fragment, cursor) else { throw failure("Обрезан sample_duration") }
                duration = value; cursor += 4
            }
            if flags & 0x000200 != 0 {
                guard let value = uint32(fragment, cursor) else { throw failure("Обрезан sample_size") }
                size = value; cursor += 4
            } else { throw failure("В trun отсутствует sample_size") }
            if flags & 0x000400 != 0 {
                guard let value = uint32(fragment, cursor) else { throw failure("Обрезан sample_flags") }
                sampleFlags = value; cursor += 4
            }
            if flags & 0x000800 != 0 {
                guard let value = uint32(fragment, cursor) else { throw failure("Обрезан composition_time_offset") }
                composition = trunVersion == 1 ? Int64(Int32(bitPattern: value)) : Int64(value)
                cursor += 4
            }
            if size == 0 || size > 8 * 1024 * 1024 { throw failure("Недопустимый размер видеокадра") }
            totalSize += Int(size)
            samples.append(VideoSample(bytes: Data(), duration: duration, compositionOffset: composition,
                                       isSync: (sampleFlags & 0x00010000) == 0))
            if index == 0 && firstFlags == nil { firstFlags = sampleFlags }
        }
        let payloadStart = mdat.payload
        guard payloadStart + totalSize <= mdat.end else { throw failure("Размеры sample не помещаются в mdat") }
        if payloadStart + totalSize != mdat.end { throw failure("Размеры sample не совпадают с mdat") }
        var position = payloadStart
        var result: [VideoSample] = []
        cursor = trun.payload + 8
        if flags & 1 != 0 { cursor += 4 }
        if flags & 4 != 0 { cursor += 4 }
        for sample in samples {
            if flags & 0x100 != 0 { cursor += 4 }
            guard let sampleSize = uint32(fragment, cursor) else { throw failure("Некорректный sample size") }
            cursor += 4
            if flags & 0x400 != 0 { cursor += 4 }
            if flags & 0x800 != 0 { cursor += 4 }
            let end = position + Int(sampleSize)
            let raw = fragment.subdata(in: position..<end)
            position = end
            let avcc = try normalizeH264Sample(raw)
            result.append(VideoSample(bytes: avcc, duration: sample.duration,
                                      compositionOffset: sample.compositionOffset, isSync: sample.isSync))
        }
        return (decodeTime, result)
    }

    // Match the Android player's normalizeFragmentSamples() behavior:
    // validate AVC NAL headers and guarantee 4-byte length-prefixed AVCC data.
    // A sample can contain either one raw NAL or several already-prefixed NALs.
    private func normalizeH264Sample(_ data: Data) throws -> Data {
        guard !data.isEmpty else { throw failure("Пустой H.264 sample") }

        func isValidNALHeader(at offset: Int) -> Bool {
            guard offset >= 0, offset < data.count else { return false }
            let header = data[offset]
            let forbiddenZeroBit = (header & 0x80) != 0
            let nalType = header & 0x1f
            return !forbiddenZeroBit && nalType >= 1 && nalType <= 23
        }

        // First accept a complete sequence of 4-byte length-prefixed NAL units,
        // but only when every NAL header is valid (not merely the first length).
        var offset = 0
        var nalRanges: [Range<Int>] = []
        var lengthPrefixed = true
        while offset + 4 <= data.count {
            guard let length = uint32(data, offset), length > 0 else {
                lengthPrefixed = false
                break
            }
            let start = offset + 4
            let end = start + Int(length)
            guard end <= data.count, isValidNALHeader(at: start) else {
                lengthPrefixed = false
                break
            }
            nalRanges.append(start..<end)
            offset = end
        }
        if lengthPrefixed && offset == data.count && !nalRanges.isEmpty {
            return data
        }

        // Ivideon commonly sends one unprefixed AVC NAL per MP4 sample.
        // Do not mistake Annex-B start codes or malformed data for a raw NAL.
        guard isValidNALHeader(at: 0) else {
            throw failure("Некорректный H.264 NAL: нет допустимого заголовка")
        }
        var converted = Data()
        var length = UInt32(data.count).bigEndian
        withUnsafeBytes(of: &length) { converted.append(contentsOf: $0) }
        converted.append(data)
        return converted
    }

    private func findBox(type: String, in data: Data) -> MP4Box? {
        // Search the original init segment so returned offsets always refer to
        // the original Data. Recursive subdata searches shifted mdhd offsets.
        let needle = Array(type.utf8)
        guard data.count >= 8 else { return nil }
        for index in 4..<(data.count - 4) {
            guard data[index] == needle[0],
                  data[index + 1] == needle[1],
                  data[index + 2] == needle[2],
                  data[index + 3] == needle[3] else { continue }
            let start = index - 4
            guard let size = uint32(data, start),
                  size >= 8,
                  UInt64(start) + UInt64(size) <= UInt64(data.count) else { continue }
            return MP4Box(type: type, start: start, size: Int(size), header: 8)
        }
        return nil
    }

    private func boxes(in data: Data, range: Range<Int>) -> [MP4Box] {
        var result: [MP4Box] = []
        var position = range.lowerBound
        while position + 8 <= range.upperBound {
            guard let rawSize = uint32(data, position) else { break }
            let type = String(bytes: data[position+4..<position+8], encoding: .ascii) ?? ""
            var size = Int(rawSize), header = 8
            if rawSize == 1 {
                guard let large = uint64(data, position + 8), large <= UInt64(Int.max) else { break }
                size = Int(large); header = 16
            } else if rawSize == 0 { size = range.upperBound - position }
            if size < header || position + size > range.upperBound { break }
            result.append(MP4Box(type: type, start: position, size: size, header: header))
            position += size
        }
        return result
    }

    private func byte(_ data: Data, _ offset: Int) -> UInt8 {
        return offset >= 0 && offset < data.count ? data[offset] : 0
    }
    private func uint16(_ data: Data, _ offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        return (UInt16(data[offset]) << 8) | UInt16(data[offset+1])
    }
    private func uint32(_ data: Data, _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        return (UInt32(data[offset]) << 24) | (UInt32(data[offset+1]) << 16) |
               (UInt32(data[offset+2]) << 8) | UInt32(data[offset+3])
    }
    private func uint64(_ data: Data, _ offset: Int) -> UInt64? {
        guard let hi = uint32(data, offset), let lo = uint32(data, offset + 4) else { return nil }
        return (UInt64(hi) << 32) | UInt64(lo)
    }
    private func failure(_ text: String) -> Error {
        NSError(domain: "IvideonMP4", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }
}

enum IvideonPlaybackMode: String, CaseIterable {
    case original = "Обычные метки времени · без буфера"
    case rebased = "Новая шкала времени · без буфера"
    case immediate = "Показывать сразу · игнорировать время"
    case pace050 = "Подача 0,50× · вдвое быстрее"
    case pace065 = "Подача 0,65× · быстрее"
    case pace080 = "Подача 0,80× · немного быстрее"
    case pace090 = "Подача 0,90×"
    case pace100 = "Подача 1,00× · по длительности кадра"
    case pace110 = "Подача 1,10×"
    case pace125 = "Подача 1,25× · медленнее"
    case pace150 = "Подача 1,50× · заметно медленнее"

    var isPaced: Bool {
        switch self {
        case .pace050, .pace065, .pace080, .pace090, .pace100, .pace110, .pace125, .pace150:
            return true
        case .original, .rebased, .immediate:
            return false
        }
    }

    var delayMultiplier: Double {
        switch self {
        case .original, .rebased, .immediate: return 1.00
        case .pace050: return 0.50
        case .pace065: return 0.65
        case .pace080: return 0.80
        case .pace090: return 0.90
        case .pace100: return 1.00
        case .pace110: return 1.10
        case .pace125: return 1.25
        case .pace150: return 1.50
        }
    }
}

final class IvideonFullscreenViewController: UIViewController, WebSocketDelegate {
    private let preferredVideoCodec: String
    private let playbackMode: IvideonPlaybackMode
    private let compactMode: Bool

    init(videoCodec: String = "h264", playbackMode: IvideonPlaybackMode = .original, compactMode: Bool = false) {
        self.preferredVideoCodec = videoCodec
        self.playbackMode = playbackMode
        self.compactMode = compactMode
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        self.preferredVideoCodec = "h264"
        self.playbackMode = .original
        self.compactMode = false
        super.init(coder: coder)
    }
    private let videoLayer = AVSampleBufferDisplayLayer()
    private let status = UILabel()
    private let motionLamp = UIView()
    private let motionLampLabel = UILabel()
    private var motionDetector: MotionDetector?
    private var socket: Starscream.WebSocket?
    private let decoder = IvideonMP4Decoder()
    private var reconnecting = false
    private var stopped = false
    private var nextDecodeTime: UInt64 = 0
    private var firstDecodeTime: UInt64?
    private var configured = false
    private var negotiatedCodec = "не получен"
    private var initSegmentBytes = 0
    private var binaryMessageCount = 0
    private var parsedSampleCount = 0
    private var enqueuedSampleCount = 0
    private var lastFragmentBytes = 0
    private var pacedFrames: [CMSampleBuffer] = []
    private var pacedPlaybackActive = false

    private func updateDiagnostics(_ headline: String) {
        let layerState: String
        switch videoLayer.status {
        case .unknown: layerState = "unknown"
        case .rendering: layerState = "rendering"
        case .failed: layerState = "failed"
        @unknown default: layerState = "unknown"
        }
        let layerError = videoLayer.error.map { $0.localizedDescription } ?? "нет"
        status.text = "\(headline)\nРежим: \(playbackMode.rawValue)\nКодек: \(negotiatedCodec) · init: \(initSegmentBytes) Б\nWebSocket binary: \(binaryMessageCount) · последний пакет: \(lastFragmentBytes) Б\nКадров разобрано: \(parsedSampleCount) · передано экрану: \(enqueuedSampleCount)\nAVSampleBufferDisplayLayer: \(layerState)\nОшибка слоя: \(layerError)"
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.clipsToBounds = true
        // Явно разрешаем короткие звуковые оповещения даже при беззвучном переключателе.
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Видео и детектор продолжают работать, даже если аудиосессия недоступна.
        }
        videoLayer.videoGravity = .resizeAspectFill
        videoLayer.backgroundColor = UIColor.black.cgColor
        view.layer.addSublayer(videoLayer)

        // Единственный элемент поверх камеры — индикатор движения.
        motionLamp.backgroundColor = UIColor(white: 0.45, alpha: 1)
        motionLamp.layer.cornerRadius = 9
        motionLamp.layer.borderWidth = 1.5
        motionLamp.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
        motionLamp.translatesAutoresizingMaskIntoConstraints = false

        motionLampLabel.text = "ДВИЖЕНИЕ"
        motionLampLabel.textColor = .white
        motionLampLabel.font = .systemFont(ofSize: 13, weight: .bold)
        motionLampLabel.translatesAutoresizingMaskIntoConstraints = false

        let indicator = UIStackView(arrangedSubviews: [motionLamp, motionLampLabel])
        indicator.axis = .horizontal
        indicator.alignment = .center
        indicator.spacing = 9
        indicator.backgroundColor = UIColor.black.withAlphaComponent(0.62)
        indicator.layer.cornerRadius = 18
        indicator.isLayoutMarginsRelativeArrangement = true
        indicator.layoutMargins = UIEdgeInsets(top: 9, left: 13, bottom: 9, right: 15)
        indicator.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(indicator)

        NSLayoutConstraint.activate([
            motionLamp.widthAnchor.constraint(equalToConstant: 18),
            motionLamp.heightAnchor.constraint(equalToConstant: 18),
            indicator.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 14),
            indicator.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        videoLayer.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        stopped = false

        // Не запускаем сетевой видеопоток в тот же момент, когда UIKit
        // впервые показывает главный экран. На старых устройствах это
        // может перегрузить запуск приложения вместе с построением интерфейса.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self = self, !self.stopped, self.viewIfLoaded?.window != nil else { return }
            self.connect()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stop()
    }

    deinit { stop() }

    @objc private func closeTapped() { dismiss(animated: true) }

    private func connect() {
        guard !stopped, !reconnecting else { return }
        reconnecting = true
        status.text = "Получение адреса видеопотока…"
        IvideonAPI.shared.liveStreamURL(videoCodec: preferredVideoCodec) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, !self.stopped else { return }
                self.reconnecting = false
                switch result {
                case .success(let url):
                    var request = URLRequest(url: url)
                    request.timeoutInterval = 30
                    let ws = Starscream.WebSocket(request: request)
                    ws.delegate = self
                    self.socket = ws
                    self.status.text = "Подключение к камере…"
                    ws.connect()
                case .failure(let error):
                    self.status.text = error.localizedDescription
                    self.retry()
                }
            }
        }
    }

    func didReceive(event: WebSocketEvent, client: WebSocketClient) {
        switch event {
        case .connected:
            DispatchQueue.main.async { self.updateDiagnostics("WebSocket подключён · ожидание init-сегмента") }
        case .text(let text):
            handleText(text)
        case .binary(let data):
            handleFragment(data)
        case .disconnected(let reason, _):
            DispatchQueue.main.async {
                self.status.text = "Поток отключён: \(reason)"
                self.socket = nil
                self.retry()
            }
        case .error(let error):
            DispatchQueue.main.async {
                self.status.text = "Ошибка WebSocket: \(error?.localizedDescription ?? "неизвестно")"
                self.socket = nil
                self.retry()
            }
        default: break
        }
    }

    private func handleText(_ text: String) {
        guard let data = text.data(using: .utf8),
              let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        if message["type"] as? String == "error" {
            let reason = message["value"] as? String ?? message["message"] as? String ?? "Ошибка потока"
            DispatchQueue.main.async { self.status.text = reason }
            return
        }
        guard message["type"] as? String == "stream-init" else { return }
        let codecString = (message["codec_string"] as? String ?? message["codec"] as? String ?? "не указан").lowercased()
        negotiatedCodec = codecString
        guard let encoded = message["data"] as? String,
              let initData = Data(base64Encoded: encoded) else {
            DispatchQueue.main.async { self.updateDiagnostics("Получен stream-init, но в нём нет base64 data") }
            return
        }
        initSegmentBytes = initData.count
        if !codecString.isEmpty && codecString != "не указан" &&
            !codecString.split(separator: ",").contains(where: { $0.hasPrefix("avc1") || $0 == "h264" }) {
            DispatchQueue.main.async {
                self.updateDiagnostics("Сервер согласовал неподдерживаемый декодером кодек")
            }
            return // Never pass a non-H.264 init segment to the H.264 parser.
        }
        do {
            try decoder.configure(initSegment: initData)
            motionDetector = nil
            if let format = decoder.formatDescription {
                motionDetector = MotionDetector(formatDescription: format) { [weak self] active in
                    guard let self = self else { return }
                    self.motionLamp.backgroundColor = active
                        ? UIColor(red: 0.12, green: 0.88, blue: 0.28, alpha: 1)
                        : UIColor(white: 0.45, alpha: 1)

                    // Короткий системный звук только при переходе в состояние движения.
                    if active {
                        AudioServicesPlaySystemSound(1104)
                    }
                }
            }
            configured = true
            nextDecodeTime = 0
            firstDecodeTime = nil
            DispatchQueue.main.async {
                self.videoLayer.flush()
                self.pacedFrames.removeAll(keepingCapacity: true)
                self.pacedPlaybackActive = false
                let description = self.playbackMode.isPaced
                    ? "Init-сегмент H.264 разобран · плавная подача без ожидания буфера"
                    : "Init-сегмент H.264 разобран · режим без буфера"
                self.updateDiagnostics(description)
            }
        } catch {
            DispatchQueue.main.async { self.updateDiagnostics("Ошибка init-сегмента: \(error.localizedDescription)") }
        }
    }

    private func handleFragment(_ data: Data) {
        binaryMessageCount += 1
        lastFragmentBytes = data.count
        guard configured else {
            DispatchQueue.main.async { self.updateDiagnostics("Приходят binary-пакеты, но init-сегмент ещё не разобран") }
            return
        }
        do {
            guard let parsed = try decoder.samples(from: data) else {
                DispatchQueue.main.async { self.updateDiagnostics("Пакет пропущен (другая дорожка, вероятно аудио)") }
                return
            }
            let (decodeTime, samples) = parsed
            parsedSampleCount += samples.count
            if firstDecodeTime == nil { firstDecodeTime = decodeTime }
            let playbackStart = firstDecodeTime ?? decodeTime
            let adjustedDecodeTime = (playbackMode.isPaced) ? (decodeTime >= playbackStart ? decodeTime - playbackStart : 0) : decodeTime
            var timestamp = adjustedDecodeTime
            var readySamples: [(CMSampleBuffer, Bool)] = []
            for sample in samples {
                guard let format = decoder.formatDescription else { continue }
                var block: CMBlockBuffer?
                let blockStatus = CMBlockBufferCreateWithMemoryBlock(
                    allocator: kCFAllocatorDefault,
                    memoryBlock: nil,
                    blockLength: sample.bytes.count,
                    blockAllocator: kCFAllocatorDefault,
                    customBlockSource: nil,
                    offsetToData: 0,
                    dataLength: sample.bytes.count,
                    flags: 0,
                    blockBufferOut: &block
                )
                guard blockStatus == kCMBlockBufferNoErr, let blockBuffer = block else {
                    throw NSError(domain: "Ivideon", code: Int(blockStatus), userInfo: [NSLocalizedDescriptionKey: "Не удалось создать видеобуфер"])
                }
                let copyStatus = sample.bytes.withUnsafeBytes { raw -> OSStatus in
                    guard let base = raw.baseAddress else { return -1 }
                    return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: sample.bytes.count)
                }
                guard copyStatus == kCMBlockBufferNoErr else {
                    throw NSError(domain: "Ivideon", code: Int(copyStatus), userInfo: [NSLocalizedDescriptionKey: "Не удалось записать видеокадр"])
                }
                var timing = CMSampleTimingInfo(
                    duration: CMTime(value: Int64(sample.duration), timescale: decoder.timescale),
                    presentationTimeStamp: CMTime(value: Int64(bitPattern: timestamp) + sample.compositionOffset, timescale: decoder.timescale),
                    decodeTimeStamp: CMTime(value: Int64(bitPattern: timestamp), timescale: decoder.timescale)
                )
                var sampleSize = sample.bytes.count
                var sampleBuffer: CMSampleBuffer?
                let statusCode = CMSampleBufferCreateReady(
                    allocator: kCFAllocatorDefault,
                    dataBuffer: blockBuffer,
                    formatDescription: format,
                    sampleCount: 1,
                    sampleTimingEntryCount: 1,
                    sampleTimingArray: &timing,
                    sampleSizeEntryCount: 1,
                    sampleSizeArray: &sampleSize,
                    sampleBufferOut: &sampleBuffer
                )
                guard statusCode == noErr, let ready = sampleBuffer else {
                    throw NSError(domain: "Ivideon", code: Int(statusCode), userInfo: [NSLocalizedDescriptionKey: "Не удалось создать sample buffer"])
                }
                let attachments = CMSampleBufferGetSampleAttachmentsArray(ready, createIfNecessary: true)
                if let attachments = attachments, CFArrayGetCount(attachments) > 0 {
                    let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
                    let key = Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque()
                    let value = Unmanaged.passUnretained(sample.isSync ? kCFBooleanFalse : kCFBooleanTrue).toOpaque()
                    CFDictionarySetValue(dictionary, key, value)
                    if self.playbackMode == .immediate {
                        let displayKey = Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque()
                        CFDictionarySetValue(dictionary, displayKey, Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
                    }
                    // In immediate mode the display layer is explicitly asked not to wait
                    // for presentation timestamps. Other modes preserve frame cadence.
                }
                motionDetector?.submit(ready)
                readySamples.append((ready, sample.isSync))
                timestamp += UInt64(sample.duration)
            }
            nextDecodeTime = timestamp

            DispatchQueue.main.async {
                if self.videoLayer.status == .failed { self.videoLayer.flush() }

                // Three diagnostic modes feed frames immediately, without batching.
                // This isolates timestamp handling from the buffering strategy.
                if !self.playbackMode.isPaced {
                    for (frame, _) in readySamples {
                        self.videoLayer.enqueue(frame)
                        self.enqueuedSampleCount += 1
                    }
                    self.updateDiagnostics("Кадры передаются сразу · без накопления")
                    return
                }

                // Paced mode starts as soon as the first frames arrive.
                // Frames are queued and submitted one-by-one using their media durations,
                // without waiting for a four-second prebuffer.
                for (frame, _) in readySamples {
                    self.pacedFrames.append(frame)
                }
                if !self.pacedPlaybackActive && !self.pacedFrames.isEmpty {
                    self.pacedPlaybackActive = true
                    self.playNextPacedFrame()
                }
                self.updateDiagnostics("Плавная подача без стартового буфера · в очереди \(self.pacedFrames.count) кадров")
            }
        } catch {
            DispatchQueue.main.async { self.updateDiagnostics("Ошибка разбора видеопакета: \(error.localizedDescription)") }
        }
    }

    private func playNextPacedFrame() {
        guard !stopped, pacedPlaybackActive else { return }
        guard !pacedFrames.isEmpty else {
            pacedPlaybackActive = false
            updateDiagnostics("Очередь пуста · ждём следующие кадры")
            return
        }
        let frame = pacedFrames.removeFirst()
        videoLayer.enqueue(frame)
        enqueuedSampleCount += 1
        let seconds = CMTimeGetSeconds(CMSampleBufferGetDuration(frame))
        let baseDelay = seconds.isFinite && seconds > 0 ? min(max(seconds, 0.005), 0.25) : 1.0 / 25.0
        let delay = min(max(baseDelay * playbackMode.delayMultiplier, 0.003), 0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.playNextPacedFrame()
        }
    }

    private func retry() {
        guard !stopped, !reconnecting else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.connect() }
    }

    private func stop() {
        stopped = true
        socket?.disconnect()
        socket = nil
        videoLayer.flush()
        pacedFrames.removeAll(keepingCapacity: false)
        pacedPlaybackActive = false
        motionDetector = nil
    }
}
