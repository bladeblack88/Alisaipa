import Foundation
import AVFoundation
import AudioToolbox
import CoreMedia

struct IvideonAudioSample {
    let bytes: Data
    let duration: UInt32
}

final class IvideonAudioTrackDecoder {
    private(set) var trackID: UInt32 = 0
    private(set) var timescale: Int32 = 0
    private(set) var codecName = "не найден"
    private(set) var formatDescription: CMAudioFormatDescription?
    private var defaultSampleDuration: UInt32?
    private var defaultSampleSize: UInt32?

    func configure(initSegment: Data) throws {
        guard let moov = findTopBox("moov", in: initSegment) else {
            throw failure("В init-сегменте нет moov")
        }
        let tracks = children(in: initSegment, range: moov.payload..<moov.end).filter { $0.type == "trak" }
        for track in tracks {
            let range = track.payload..<track.end
            guard let mdia = findBox("mdia", in: initSegment, range: range),
                  let hdlr = findBox("hdlr", in: initSegment, range: mdia.payload..<mdia.end),
                  hdlr.payload + 12 <= hdlr.end else { continue }
            let handler = String(data: initSegment[(hdlr.payload + 8)..<(hdlr.payload + 12)], encoding: .ascii)
            guard handler == "soun",
                  let tkhd = findBox("tkhd", in: initSegment, range: range),
                  let mdhd = findBox("mdhd", in: initSegment, range: mdia.payload..<mdia.end),
                  let minf = findBox("minf", in: initSegment, range: mdia.payload..<mdia.end),
                  let stbl = findBox("stbl", in: initSegment, range: minf.payload..<minf.end),
                  let stsd = findBox("stsd", in: initSegment, range: stbl.payload..<stbl.end) else { continue }

            let tkhdVersion = byte(initSegment, tkhd.payload)
            guard let id = u32(initSegment, tkhd.payload + (tkhdVersion == 1 ? 20 : 12)) else { continue }
            let mdhdVersion = byte(initSegment, mdhd.payload)
            guard let scale = u32(initSegment, mdhd.payload + (mdhdVersion == 1 ? 20 : 12)), scale > 0 else { continue }
            guard stsd.payload + 16 <= stsd.end else { continue }

            let entryStart = stsd.payload + 8
            guard let entrySize = u32(initSegment, entryStart), entrySize >= 36,
                  entryStart + Int(entrySize) <= stsd.end else { continue }
            let entryType = ascii(initSegment, entryStart + 4, 4)
            let channels = u16(initSegment, entryStart + 24) ?? 1
            let sampleRateFixed = u32(initSegment, entryStart + 32) ?? (UInt32(48000) << 16)
            let sampleRate = Double(sampleRateFixed >> 16)
            let entryEnd = entryStart + Int(entrySize)
            let childStart = entryStart + 36
            let entryChildren = childStart < entryEnd
                ? children(in: initSegment, range: childStart..<entryEnd) : []
            let esds = entryChildren.first(where: { $0.type == "esds" })
            let asc = esds.flatMap { decoderSpecificInfo(in: initSegment, box: $0) }

            var asbd = AudioStreamBasicDescription()
            asbd.mSampleRate = sampleRate > 0 ? sampleRate : 48000
            asbd.mChannelsPerFrame = UInt32(max(1, channels))
            var cookie: Data?
            switch entryType {
            case "mp4a":
                guard let asc = asc, asc.count >= 2 else {
                    throw failure("Аудиодорожка AAC найдена, но AudioSpecificConfig отсутствует")
                }
                asbd.mFormatID = kAudioFormatMPEG4AAC
                asbd.mFramesPerPacket = 1024
                cookie = asc
                codecName = "AAC"
            case ".mp3", "mp3 ":
                asbd.mFormatID = kAudioFormatMPEGLayer3
                asbd.mFramesPerPacket = 1152
                codecName = "MP3"
            case "alaw":
                asbd.mFormatID = kAudioFormatALaw
                asbd.mFramesPerPacket = 1
                asbd.mBytesPerPacket = UInt32(max(1, channels))
                asbd.mBytesPerFrame = UInt32(max(1, channels))
                asbd.mBitsPerChannel = 8
                codecName = "G.711 A-law"
            case "ulaw":
                asbd.mFormatID = kAudioFormatULaw
                asbd.mFramesPerPacket = 1
                asbd.mBytesPerPacket = UInt32(max(1, channels))
                asbd.mBytesPerFrame = UInt32(max(1, channels))
                asbd.mBitsPerChannel = 8
                codecName = "G.711 μ-law"
            default:
                throw failure("Кодек аудиодорожки пока не поддерживается: \(entryType)")
            }

            var description: CMAudioFormatDescription?
            let status: OSStatus
            if let cookie = cookie {
                status = cookie.withUnsafeBytes { raw in
                    CMAudioFormatDescriptionCreate(
                        allocator: kCFAllocatorDefault,
                        asbd: &asbd,
                        layoutSize: 0,
                        layout: nil,
                        magicCookieSize: cookie.count,
                        magicCookie: raw.baseAddress,
                        extensions: nil,
                        formatDescriptionOut: &description
                    )
                }
            } else {
                status = CMAudioFormatDescriptionCreate(
                    allocator: kCFAllocatorDefault,
                    asbd: &asbd,
                    layoutSize: 0,
                    layout: nil,
                    magicCookieSize: 0,
                    magicCookie: nil,
                    extensions: nil,
                    formatDescriptionOut: &description
                )
            }
            guard status == noErr, let desc = description else {
                throw failure("Не удалось создать аудиоформат (\(status))")
            }
            trackID = id
            timescale = Int32(min(scale, UInt32(Int32.max)))
            formatDescription = desc
            return
        }
        throw failure("В MP4 init-сегменте не найдена аудиодорожка")
    }

    func samples(from fragment: Data) throws -> (UInt64, [IvideonAudioSample])? {
        let top = children(in: fragment, range: 0..<fragment.count)
        guard let moof = top.first(where: { $0.type == "moof" }),
              let mdat = top.first(where: { $0.type == "mdat" }) else { return nil }
        let trafs = children(in: fragment, range: moof.payload..<moof.end).filter { $0.type == "traf" }
        guard let traf = trafs.first(where: { candidate in
            guard let tfhd = findBox("tfhd", in: fragment, range: candidate.payload..<candidate.end) else { return false }
            return u32(fragment, tfhd.payload + 4) == trackID
        }) else { return nil }
        let range = traf.payload..<traf.end
        guard let tfhd = findBox("tfhd", in: fragment, range: range),
              let tfdt = findBox("tfdt", in: fragment, range: range),
              let trun = findBox("trun", in: fragment, range: range) else {
            throw failure("В аудиофрагменте отсутствует tfhd/tfdt/trun")
        }
        let tfhdFlags = (UInt32(byte(fragment, tfhd.payload + 1)) << 16) |
                        (UInt32(byte(fragment, tfhd.payload + 2)) << 8) |
                        UInt32(byte(fragment, tfhd.payload + 3))
        var tfhdCursor = tfhd.payload + 8
        var fragmentDefaultDuration: UInt32?
        var fragmentDefaultSize: UInt32?
        var baseOffset: UInt64?
        if tfhdFlags & 1 != 0 {
            baseOffset = u64(fragment, tfhdCursor)
            tfhdCursor += 8
        }
        if tfhdFlags & 8 != 0 { fragmentDefaultDuration = u32(fragment, tfhdCursor); tfhdCursor += 4 }
        if tfhdFlags & 16 != 0 { fragmentDefaultSize = u32(fragment, tfhdCursor); tfhdCursor += 4 }

        let tfdtVersion = byte(fragment, tfdt.payload)
        guard let decodeTime = tfdtVersion == 1 ? u64(fragment, tfdt.payload + 4) : u32(fragment, tfdt.payload + 4).map(UInt64.init) else {
            throw failure("Некорректный tfdt аудиодорожки")
        }
        let version = byte(fragment, trun.payload)
        let flags = (UInt32(byte(fragment, trun.payload + 1)) << 16) |
                    (UInt32(byte(fragment, trun.payload + 2)) << 8) |
                    UInt32(byte(fragment, trun.payload + 3))
        guard let count = u32(fragment, trun.payload + 4), count > 0, count < 10000 else {
            throw failure("Некорректный sample_count аудио")
        }
        var cursor = trun.payload + 8
        var dataOffset: Int32?
        if flags & 1 != 0 {
            guard let raw = u32(fragment, cursor) else { throw failure("Обрезан audio data_offset") }
            dataOffset = Int32(bitPattern: raw); cursor += 4
        }
        if flags & 4 != 0 { cursor += 4 }

        var samples: [IvideonAudioSample] = []
        var totalSize = 0
        for _ in 0..<Int(count) {
            var duration = fragmentDefaultDuration ?? 1024
            var size = fragmentDefaultSize ?? 0
            if flags & 0x100 != 0 {
                guard let value = u32(fragment, cursor) else { throw failure("Обрезан audio duration") }
                duration = value; cursor += 4
            }
            if flags & 0x200 != 0 {
                guard let value = u32(fragment, cursor) else { throw failure("Обрезан audio sample size") }
                size = value; cursor += 4
            }
            if flags & 0x400 != 0 { cursor += 4 }
            if flags & 0x800 != 0 { cursor += 4 }
            guard size > 0, size <= 1024 * 1024 else { throw failure("Некорректный размер аудиосэмпла") }
            samples.append(IvideonAudioSample(bytes: Data(), duration: duration))
            totalSize += Int(size)
        }

        let base: Int64
        if let explicit = baseOffset {
            base = Int64(bitPattern: explicit)
        } else if tfhdFlags & 0x020000 != 0 {
            base = Int64(moof.start)
        } else if trafs.count == 1 {
            base = Int64(mdat.payload)
        } else {
            throw failure("Несколько дорожек MP4: у аудио нет явного data_offset")
        }
        let start: Int64
        if let offset = dataOffset {
            let (sum, overflow) = base.addingReportingOverflow(Int64(offset))
            guard !overflow else { throw failure("Переполнение audio data_offset") }
            start = sum
        } else if trafs.count == 1 {
            start = Int64(mdat.payload)
        } else {
            throw failure("В аудиодорожке нет data_offset")
        }
        guard start >= Int64(mdat.payload), start <= Int64(mdat.end),
              Int64(totalSize) <= Int64(mdat.end) - start else {
            throw failure("Аудиоданные выходят за пределы mdat")
        }
        var position = Int(start)
        var result: [IvideonAudioSample] = []
        for sample in samples {
            // The sizes are read again from the corresponding trun entries below.
            _ = sample
        }
        cursor = trun.payload + 8
        if flags & 1 != 0 { cursor += 4 }
        if flags & 4 != 0 { cursor += 4 }
        for _ in 0..<Int(count) {
            var duration = fragmentDefaultDuration ?? 1024
            var size = fragmentDefaultSize ?? 0
            if flags & 0x100 != 0 { duration = u32(fragment, cursor) ?? duration; cursor += 4 }
            if flags & 0x200 != 0 { size = u32(fragment, cursor) ?? size; cursor += 4 }
            if flags & 0x400 != 0 { cursor += 4 }
            if flags & 0x800 != 0 { cursor += 4 }
            let end = position + Int(size)
            result.append(IvideonAudioSample(bytes: fragment.subdata(in: position..<end), duration: duration))
            position = end
        }
        return (decodeTime, result)
    }

    private func decoderSpecificInfo(in data: Data, box: Box) -> Data? {
        let start = box.payload + 4
        guard start < box.end else { return nil }
        var index = start
        while index < box.end {
            if data[index] == 0x05 {
                var cursor = index + 1
                var length = 0
                var valid = false
                for _ in 0..<4 {
                    guard cursor < box.end else { break }
                    let value = data[cursor]; cursor += 1
                    length = (length << 7) | Int(value & 0x7f)
                    if value & 0x80 == 0 { valid = true; break }
                }
                if valid, length >= 2, cursor + length <= box.end {
                    return data.subdata(in: cursor..<(cursor + length))
                }
            }
            index += 1
        }
        return nil
    }

    private struct Box { let type: String; let start: Int; let size: Int; let header: Int
        var payload: Int { start + header }; var end: Int { start + size } }
    private func findTopBox(_ type: String, in data: Data) -> Box? {
        children(in: data, range: 0..<data.count).first(where: { $0.type == type })
    }
    private func findBox(_ type: String, in data: Data, range: Range<Int>) -> Box? {
        children(in: data, range: range).first(where: { $0.type == type })
    }
    private func children(in data: Data, range: Range<Int>) -> [Box] {
        var result: [Box] = []; var offset = range.lowerBound
        while offset + 8 <= range.upperBound {
            guard let raw = u32(data, offset) else { break }
            let type = ascii(data, offset + 4, 4)
            var size = Int(raw); var header = 8
            if raw == 1, let large = u64(data, offset + 8), large <= UInt64(Int.max) { size = Int(large); header = 16 }
            else if raw == 0 { size = range.upperBound - offset }
            if size < header || offset + size > range.upperBound { break }
            result.append(Box(type: type, start: offset, size: size, header: header)); offset += size
        }
        return result
    }
    private func byte(_ d: Data, _ i: Int) -> UInt8 { i >= 0 && i < d.count ? d[i] : 0 }
    private func u16(_ d: Data, _ i: Int) -> UInt16? {
        guard i >= 0, i + 2 <= d.count else { return nil }
        return UInt16(d[i]) << 8 | UInt16(d[i + 1])
    }
    private func u32(_ d: Data, _ i: Int) -> UInt32? {
        guard i >= 0, i + 4 <= d.count else { return nil }
        return UInt32(d[i]) << 24 | UInt32(d[i+1]) << 16 | UInt32(d[i+2]) << 8 | UInt32(d[i+3])
    }
    private func u64(_ d: Data, _ i: Int) -> UInt64? {
        guard let high = u32(d, i), let low = u32(d, i + 4) else { return nil }
        return UInt64(high) << 32 | UInt64(low)
    }
    private func ascii(_ d: Data, _ i: Int, _ n: Int) -> String {
        guard i >= 0, i + n <= d.count else { return "" }
        return String(data: d[i..<(i+n)], encoding: .ascii) ?? ""
    }
    private func failure(_ message: String) -> Error {
        NSError(domain: "IvideonAudio", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
