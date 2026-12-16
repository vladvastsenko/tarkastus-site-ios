import Foundation
import CoreGraphics
import ImageIO

@main struct SignatureRasterTests {
    static func check(_ image: CGImage, width: Int, height: Int) {
        let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.interpolationQuality = .none
        context.draw(image,in:CGRect(x:0,y:0,width:CGFloat(width),height:CGFloat(height)))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        func pixel(_ x:Int,_ y:Int)->[UInt8] {
            let i=(y*width+x)*4
            return [bytes[i],bytes[i+1],bytes[i+2]]
        }
        let corners=[pixel(0,0),pixel(width-1,0),pixel(0,height-1),pixel(width-1,height-1)]
        precondition(corners.allSatisfy{$0.allSatisfy{$0>=250}}, "Transparent corners must be white, not pink")
        precondition(pixel(width/2,height/2).allSatisfy{$0<=10}, "Black signature ink must remain black")
        let gray=pixel(width*3/16,height/2)
        precondition(gray.allSatisfy{(115...140).contains($0)}, "Semi-transparent black ink must blend to neutral gray")
    }
    static func main() throws {
        // Transparent pixels contain hidden magenta RGB; center is black.
        let png=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAJUlEQVR4nGP8z7CFAR9gwitLtAJGBp8GKP2fkcHnP0kmMNLekQBnqgbaF2PS5wAAAABJRU5ErkJggg==")!
        let saved=try SignatureRaster.normalizedPNG(png)
        let source=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(saved as CFData,nil)!,0,nil)!
        let image=try SignatureRaster.whiteBackground(source)
        precondition(image.alphaInfo == .noneSkipLast || image.alphaInfo == .noneSkipFirst || image.alphaInfo == .none)
        check(image,width:8,height:8)
        let data=NSMutableData()
        let consumer=CGDataConsumer(data:data as CFMutableData)!
        var box=CGRect(x:0,y:0,width:80,height:80)
        let pdf=CGContext(consumer:consumer,mediaBox:&box,nil)!
        pdf.beginPDFPage(nil);pdf.interpolationQuality = .none;pdf.draw(image,in:box);pdf.endPDFPage();pdf.closePDF()
        let doc=CGPDFDocument(CGDataProvider(data:data as CFData)!)!
        precondition(doc.numberOfPages==1)
        let raster=CGContext(data:nil,width:80,height:80,bitsPerComponent:8,bytesPerRow:320,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        raster.setFillColor(red:1,green:1,blue:1,alpha:1);raster.fill(box)
        raster.interpolationQuality = .none
        raster.drawPDFPage(doc.page(at:1)!)
        check(raster.makeImage()!,width:80,height:80)
        print("Signature PNG alpha and rendered PDF: white, black and neutral gray verified")
    }
}
