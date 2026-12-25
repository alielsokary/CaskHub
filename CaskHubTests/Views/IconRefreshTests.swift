//
//  IconRefreshTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 09/09/2026.
//  Copyright © 2026 BuildingLink. All rights reserved.

@testable import CaskHub
import Observation
import SwiftUI
import Synchronization
import XCTest

private final class IconRefreshProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest) async -> Data?
    static let handler = Mutex<Handler>({ _ in nil })
    static let requests = Mutex<[URLRequest]>([])
    private var responseTask: Task<Void, Never>?

    override static func canInit(with _: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.withLock { $0.append(request) }
        let respond = Self.handler.withLock { $0 }
        responseTask = Task {
            guard let data = await respond(request) else {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
                return
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() { responseTask?.cancel() }
}

private actor IconResponseGate {
    private var continuation: CheckedContinuation<Data?, Never>?

    func wait(started: XCTestExpectation) async -> Data? {
        await withCheckedContinuation {
            continuation = $0
            started.fulfill()
        }
    }

    func release(_ data: Data) {
        continuation?.resume(returning: data)
        continuation = nil
    }
}

@MainActor
final class IconRefreshTests: XCTestCase {
    private func png(red: Bool) -> Data {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        let pixels = bitmap.bitmapData!
        for pixel in 0..<4 {
            pixels[pixel * 4] = red ? 255 : 0
            pixels[pixel * 4 + 1] = red ? 0 : 255
            pixels[pixel * 4 + 2] = 0
            pixels[pixel * 4 + 3] = 255
        }
        return bitmap.representation(using: .png, properties: [:])!
    }

    private func cache(_ directory: URL) -> ImageCacheService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [IconRefreshProtocol.self]
        let cache = ImageCacheService(session: URLSession(configuration: config), diskCache: IconDiskCache(directory: directory))
        return cache
    }

    private func metadata(hash: String?) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["version": 1, "hashes": hash.map { ["antinote": $0] } ?? [:]])
    }

    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("icon-refresh-\(UUID().uuidString)")
    }

    func test_normalized_icons_trim_padding_preserve_shape_and_original_cache_bytes() async throws {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 100, pixelsHigh: 100,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        let pixels = bitmap.bitmapData!
        pixels.initialize(repeating: 0, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        for row in 30..<50 {
            for column in 20..<60 {
                let offset = row * bitmap.bytesPerRow + column * 4
                pixels[offset] = 255
                pixels[offset + 3] = 255
            }
        }
        pixels[3] = 1 // A nearly invisible shadow tail must not set the bounds.
        let original = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        for mode in 0..<4 {
            let directory = directory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let disk = IconDiskCache(directory: directory)
            if mode < 2 { try await disk.store(original, token: "antinote", generation: 0, fromCaskFlow: true) }
            IconRefreshProtocol.handler.withLock { $0 = { _ in original } }
            let images = cache(directory)
            if mode.isMultiple(of: 2) {
                images.applyIconManifest(try metadata(hash: ImageCacheService.gitBlobHash(original)))
            }
            async let first = images.image(for: Cask.preview(token: "antinote"))
            async let second = images.image(for: Cask.preview(token: "antinote"))
            let (loaded, concurrent) = await (first, second)
            let image = try XCTUnwrap(loaded)
            XCTAssertTrue(concurrent === image)
            XCTAssertEqual(image.size, NSSize(width: 46, height: 26))
            let raster = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let result = NSBitmapImageRep(cgImage: raster)
            XCTAssertEqual(result.colorAt(x: 3, y: 13)?.alphaComponent, 1)
            XCTAssertEqual(result.colorAt(x: 42, y: 13)?.alphaComponent, 1)
            let cached = await images.image(for: Cask.preview(token: "antinote"))
            XCTAssertTrue(cached === image)
            let stored = await disk.loadData(token: "antinote")
            XCTAssertEqual(stored, original)
        }
    }

    func test_normalization_preserves_empty_and_opaque_images() throws {
        for alpha: UInt8 in [0, 255] {
            let solid = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 10, pixelsHigh: 10,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )!
            solid.bitmapData!.initialize(repeating: alpha, count: solid.bytesPerRow * solid.pixelsHigh)
            let image = NSImage(cgImage: try XCTUnwrap(solid.cgImage), size: NSSize(width: 10, height: 10))
            XCTAssertEqual(IconBitmap.normalized(image).size, image.size)
        }
    }

    private func icon(side: Int, fills: [(range: Range<Int>, alpha: UInt8)]) throws -> NSImage {
        let bitmap = bitmap(side: side, fills: fills)
        return NSImage(cgImage: try XCTUnwrap(bitmap.cgImage), size: NSSize(width: side, height: side))
    }

    private func bitmap(side: Int, fills: [(range: Range<Int>, alpha: UInt8)]) -> NSBitmapImageRep {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        let pixels = bitmap.bitmapData!
        pixels.initialize(repeating: 0, count: bitmap.bytesPerRow * side)
        for fill in fills {
            for row in fill.range {
                for column in fill.range {
                    let offset = row * bitmap.bytesPerRow + column * 4
                    for channel in 0..<4 { pixels[offset + channel] = fill.alpha }
                }
            }
        }
        return bitmap
    }

    func test_normalization_crops_to_solid_body_ignoring_soft_shadow() throws {
        let shadowed = try icon(side: 100, fills: [(10..<90, 60), (16..<84, 255)])
        XCTAssertEqual(IconBitmap.normalized(shadowed).size, NSSize(width: 68, height: 68))
    }

    func test_normalization_keeps_full_bounds_of_translucent_icons() throws {
        let glass = try icon(side: 100, fills: [(10..<90, 100), (45..<55, 255)])
        XCTAssertEqual(IconBitmap.normalized(glass).size, NSSize(width: 80, height: 80))
        let faint = try icon(side: 100, fills: [(10..<90, 100)])
        XCTAssertEqual(IconBitmap.normalized(faint).size, NSSize(width: 80, height: 80))
    }

    func test_large_icons_downsample_to_display_cap() throws {
        let solid = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        solid.bitmapData!.initialize(repeating: 255, count: solid.bytesPerRow * solid.pixelsHigh)
        let image = NSImage(cgImage: try XCTUnwrap(solid.cgImage), size: NSSize(width: 256, height: 256))
        let normalized = IconBitmap.normalized(image)
        let raster = try XCTUnwrap(normalized.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(raster.width, 160)
        XCTAssertEqual(raster.height, 160)
        XCTAssertEqual(NSBitmapImageRep(cgImage: raster).colorAt(x: 80, y: 80)?.alphaComponent, 1)
    }

    func test_normalization_erases_source_shadow_left_in_body_corners() throws {
        let bitmap = bitmap(side: 100, fills: [(16..<84, 255), (16..<20, 100)])
        for row in 16..<18 {
            for column in 16..<20 {
                (bitmap.bitmapData! + row * bitmap.bytesPerRow + column * 4).update(from: [0, 0, 0, 40], count: 4)
            }
        }
        let image = NSImage(cgImage: try XCTUnwrap(bitmap.cgImage), size: NSSize(width: 100, height: 100))
        let normalized = IconBitmap.normalized(image)
        XCTAssertEqual(normalized.size, NSSize(width: 68, height: 68))
        let raster = try XCTUnwrap(normalized.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let result = NSBitmapImageRep(cgImage: raster)
        XCTAssertEqual(result.colorAt(x: 0, y: 0)?.alphaComponent, 0)
        XCTAssertEqual(try XCTUnwrap(result.colorAt(x: 0, y: 3)?.alphaComponent), 100 / 255, accuracy: 0.01)
        XCTAssertEqual(result.colorAt(x: 30, y: 30)?.alphaComponent, 1)
    }

    func test_shadow_does_not_darken_a_translucent_icon() throws {
        let shadowed = IconBitmap.shadowed(try icon(side: 80, fills: [(0..<80, 140)]))
        let raster = try XCTUnwrap(shadowed.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let center = try XCTUnwrap(NSBitmapImageRep(cgImage: raster).colorAt(x: 46, y: 46))
        XCTAssertEqual(center.alphaComponent, 140 / 255, accuracy: 0.02)
        XCTAssertEqual(center.redComponent, 1, accuracy: 0.02)
    }

    func test_shadow_is_baked_into_a_margin_around_the_icon_body() throws {
        let shadowed = IconBitmap.shadowed(try icon(side: 80, fills: [(0..<80, 255)]))
        XCTAssertEqual(shadowed.size, NSSize(width: 92, height: 92))
        let raster = try XCTUnwrap(shadowed.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let result = NSBitmapImageRep(cgImage: raster)
        XCTAssertEqual(result.colorAt(x: 46, y: 46)?.alphaComponent, 1)
        XCTAssertEqual(result.colorAt(x: 6, y: 46)?.alphaComponent, 1)
        XCTAssertEqual(result.colorAt(x: 6, y: 6)?.alphaComponent, 0)
        let below = try XCTUnwrap(result.colorAt(x: 46, y: 87)?.alphaComponent)
        XCTAssertGreaterThan(below, 0)
        XCTAssertLessThan(below, 0.3)
        XCTAssertEqual(result.colorAt(x: 46, y: 0)?.alphaComponent, 0)
    }

    func test_cached_image_is_synchronously_available_only_after_load() async throws {
        let directory = directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let data = png(red: true)
        IconRefreshProtocol.handler.withLock { $0 = { _ in data } }
        let images = cache(directory)
        XCTAssertNil(images.cachedImage(for: "antinote"))
        let image = await images.image(for: Cask.preview(token: "antinote"))
        let loaded = try XCTUnwrap(image)
        XCTAssertTrue(images.cachedImage(for: "antinote") === loaded)
    }

    func test_git_blob_hash_uses_git_header() {
        XCTAssertEqual(ImageCacheService.gitBlobHash(Data("hello".utf8)), "b6fc4c620b67d95f953a5c1c1230aaab5db5a1b0")
    }

    func test_metadata_refresh_replaces_only_changed_icons_and_survives_restart() async throws {
        let directory = directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = png(red: true), fresh = png(red: false)
        let oldHash = ImageCacheService.gitBlobHash(old), freshHash = ImageCacheService.gitBlobHash(fresh)
        XCTAssertNotEqual(oldHash, freshHash)
        let images = cache(directory)
        images.applyIconManifest(try metadata(hash: oldHash))
        let disk = IconDiskCache(directory: directory)
        try await disk.store(old, token: "antinote", generation: 0, fromCaskFlow: true)
        IconRefreshProtocol.requests.withLock { $0 = [] }
        IconRefreshProtocol.handler.withLock { $0 = { _ in fresh } }
        _ = await images.image(for: Cask.preview(token: "antinote"))
        XCTAssertTrue(IconRefreshProtocol.requests.withLock { $0.isEmpty })

        let observed = expectation(description: "hash observation invalidates view task")
        withObservationTracking {
            _ = images.iconHash(for: "antinote")
        } onChange: { observed.fulfill() }
        images.applyIconManifest(try metadata(hash: freshHash))
        await fulfillment(of: [observed], timeout: 2)
        let image = await images.image(for: Cask.preview(token: "antinote"))
        XCTAssertNotNil(image)
        let stored = await disk.loadData(token: "antinote")
        XCTAssertEqual(stored, fresh)
        XCTAssertEqual(IconRefreshProtocol.requests.withLock { $0.count }, 1)
        XCTAssertEqual(IconRefreshProtocol.requests.withLock { $0.first?.cachePolicy }, .reloadIgnoringLocalCacheData)
        XCTAssertNil(IconRefreshProtocol.requests.withLock { $0.first?.url?.query })
        XCTAssertEqual(IconRefreshProtocol.requests.withLock { $0.first?.url?.path },
                       "/gh/alielsokary/CaskFlow@icons/antinote.png")
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("icon-hashes.json").path))
        let reloadedDisk = IconDiskCache(directory: directory)
        let reloadedBytes = await reloadedDisk.loadData(token: "antinote")
        let reloadedData = try XCTUnwrap(reloadedBytes)
        XCTAssertEqual(ImageCacheService.gitBlobHash(reloadedData), freshHash)
        _ = await images.image(for: Cask.preview(token: "antinote"))
        let restarted = cache(directory)
        restarted.applyIconManifest(try metadata(hash: freshHash))
        _ = await restarted.image(for: Cask.preview(token: "antinote"))
        XCTAssertEqual(IconRefreshProtocol.requests.withLock { $0.count }, 1)
    }

    func test_legacy_icon_refreshes_once_and_stale_cdn_bytes_use_raw_fallback() async throws {
        let directory = directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = png(red: true), fresh = png(red: false)
        let hash = ImageCacheService.gitBlobHash(fresh)
        let images = cache(directory)
        images.applyIconManifest(try metadata(hash: hash))
        let disk = IconDiskCache(directory: directory)
        try await disk.store(old, token: "antinote", generation: 0, fromCaskFlow: true)
        IconRefreshProtocol.requests.withLock { $0 = [] }
        IconRefreshProtocol.handler.withLock { $0 = { request in
            request.url?.host() == "cdn.jsdelivr.net" ? old : fresh
        } }
        _ = await images.image(for: Cask.preview(token: "antinote"))
        XCTAssertEqual(IconRefreshProtocol.requests.withLock { $0.compactMap { $0.url?.host() } },
                       ["cdn.jsdelivr.net", "raw.githubusercontent.com"])
        let saved = await disk.loadData(token: "antinote")
        XCTAssertEqual(saved, fresh)
        _ = await images.image(for: Cask.preview(token: "antinote"))
        XCTAssertEqual(IconRefreshProtocol.requests.withLock { $0.count }, 2)
    }

    func test_failed_or_stale_download_preserves_old_icon_and_retries() async throws {
        let directory = directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = png(red: true), fresh = png(red: false)
        let oldHash = ImageCacheService.gitBlobHash(old)
        let images = cache(directory)
        images.applyIconManifest(try metadata(hash: ImageCacheService.gitBlobHash(fresh)))
        let disk = IconDiskCache(directory: directory)
        try await disk.store(old, token: "antinote", generation: 0, fromCaskFlow: true)
        for response in [nil, old] as [Data?] {
            IconRefreshProtocol.handler.withLock { $0 = { _ in response } }
            let image = await images.image(for: Cask.preview(token: "antinote"))
            XCTAssertNotNil(image)
            let saved = await disk.loadData(token: "antinote")
            XCTAssertEqual(saved, old)
            XCTAssertEqual(ImageCacheService.gitBlobHash(try XCTUnwrap(saved)), oldHash)
        }
        IconRefreshProtocol.handler.withLock { $0 = { _ in fresh } }
        _ = await images.image(for: Cask.preview(token: "antinote"))
        let saved = await disk.loadData(token: "antinote")
        XCTAssertEqual(saved, fresh)
    }

    func test_late_old_download_cannot_overwrite_new_revision() async throws {
        let directory = directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = png(red: true), fresh = png(red: false)
        let oldHash = ImageCacheService.gitBlobHash(old), freshHash = ImageCacheService.gitBlobHash(fresh)
        let images = cache(directory)
        images.applyIconManifest(try metadata(hash: oldHash))
        let gate = IconResponseGate()
        let started = expectation(description: "old download suspended")
        let first = Mutex(true)
        IconRefreshProtocol.handler.withLock { $0 = { _ in
            if first.withLock({ value in defer { value = false }; return value }) {
                return await gate.wait(started: started)
            }
            return fresh
        } }
        let oldTask = Task { await images.image(for: Cask.preview(token: "antinote")) }
        await fulfillment(of: [started], timeout: 3)
        images.applyIconManifest(try metadata(hash: freshHash))
        _ = await images.image(for: Cask.preview(token: "antinote"))
        await gate.release(old)
        _ = await oldTask.value
        let disk = IconDiskCache(directory: directory)
        let data = await disk.loadData(token: "antinote")
        XCTAssertEqual(data, fresh)
        XCTAssertEqual(ImageCacheService.gitBlobHash(try XCTUnwrap(data)), freshHash)
    }

    func test_visible_icon_retries_mismatch_on_independent_manifest_refresh() async throws {
        let directory = directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = png(red: true), fresh = png(red: false)
        let images = cache(directory)
        let oldHash = ImageCacheService.gitBlobHash(old)
        images.applyIconManifest(try metadata(hash: oldHash))
        let disk = IconDiskCache(directory: directory)
        try await disk.store(old, token: "antinote", generation: 0, fromCaskFlow: true)
        IconRefreshProtocol.handler.withLock { $0 = { _ in fresh } }
        let host = NSHostingView(rootView: CaskIconView(cask: Cask.preview(token: "antinote"))
            .environment(images))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 60, height: 60),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.colorSpace = .sRGB // Wide-gamut displays shift the captured colors.
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        await waitForColor(in: host, red: true)
        let manifest = try metadata(hash: ImageCacheService.gitBlobHash(fresh))
        let pngRequests = Mutex(0)
        let attempted = expectation(description: "both mutable image endpoints returned stale bytes")
        IconRefreshProtocol.handler.withLock { $0 = { request in
            if request.url?.lastPathComponent == "icons.json" { return manifest }
            if pngRequests.withLock({ $0 += 1; return $0 }) == 2 { attempted.fulfill() }
            return old
        } }
        await images.refreshIconManifest(force: true)
        await fulfillment(of: [attempted], timeout: 5)
        XCTAssertTrue(containsColor(in: host, red: true))
        IconRefreshProtocol.handler.withLock { $0 = { request in
            request.url?.lastPathComponent == "icons.json" ? manifest : fresh
        } }
        // The hash stays the same; manual refresh must retry the failed image.
        await images.refreshIconManifest(force: true)
        await waitForColor(in: host, red: false)
    }

    private func waitForColor(in view: NSView, red: Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while ContinuousClock.now < deadline {
            if containsColor(in: view, red: red) { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Expected the visible icon to become \(red ? "red" : "green")")
    }

    private func containsColor(in view: NSView, red: Bool) -> Bool {
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        for row in 0..<bitmap.pixelsHigh {
            for column in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.deviceRGB) else { continue }
                if red ? (color.redComponent > 0.8 && color.greenComponent < 0.2)
                    : (color.greenComponent > 0.8 && color.redComponent < 0.2) { return true }
            }
        }
        return false
    }

    func test_manifest_refresh_is_independent_throttled_and_preserves_good_data_on_failure() async throws {
        let directory = directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let images = cache(directory)
        let hash = ImageCacheService.gitBlobHash(png(red: false))
        let manifest = try metadata(hash: hash)
        IconRefreshProtocol.requests.withLock { $0 = [] }
        IconRefreshProtocol.handler.withLock { $0 = { _ in manifest } }
        await images.refreshIconManifest()
        await images.refreshIconManifest()
        XCTAssertEqual(images.iconHash(for: "antinote"), hash)
        XCTAssertEqual(IconRefreshProtocol.requests.withLock { $0.count }, 1)
        XCTAssertEqual(IconRefreshProtocol.requests.withLock { $0.first?.url?.path },
                       "/alielsokary/CaskFlow/icons/icons.json")
        for data in [nil, Data("{}".utf8), Data(#"{"version":2,"hashes":{}}"#.utf8),
                     try metadata(hash: "invalid")] as [Data?] {
            IconRefreshProtocol.handler.withLock { $0 = { _ in data } }
            await images.refreshIconManifest(force: true)
            XCTAssertEqual(images.iconHash(for: "antinote"), hash)
        }
        XCTAssertEqual(IconRefreshProtocol.requests.withLock { $0.count }, 5)
    }
}
