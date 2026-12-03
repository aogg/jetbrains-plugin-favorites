// ocr.swift —— 用 macOS Vision 对截图做文字识别（capture_menus.sh 的「菜单里有没有『书签』」判定用）
//
// 背景：右键菜单/主菜单是独立 NSMenu 窗口，菜单项文字不进 peekaboo/AX 树，
//       所以只能从截图里取文字；Vision OCR 结果落成 <png>.ocr.txt，作为可机读的文本证据。
//
// 用法： ocr <png路径>      输出：每行一段识别文本
// 退出码：0=识别完成；2=参数缺失；3=图片读不出；4=Vision 执行失败
import Foundation
import Vision
import AppKit

let args = CommandLine.arguments
guard args.count > 1 else {
    FileHandle.standardError.write("usage: ocr <png>\n".data(using: .utf8)!)
    exit(2)
}
let path = args[1]
guard let image = NSImage(contentsOfFile: path),
      let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let cgImage = bitmap.cgImage else {
    FileHandle.standardError.write("cannot load image: \(path)\n".data(using: .utf8)!)
    exit(3)
}

let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]

let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
do {
    try handler.perform([request])
} catch {
    FileHandle.standardError.write("vision failed: \(error)\n".data(using: .utf8)!)
    exit(4)
}
for observation in (request.results ?? []) {
    if let candidate = observation.topCandidates(1).first {
        print(candidate.string)
    }
}
