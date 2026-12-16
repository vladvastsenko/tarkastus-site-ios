import SwiftUI

// Geometry and stroke weights match the Android SiteModuleIcon (24-unit canvas).
// Text uses the system's dynamic type and the current interface language.
struct SiteModuleLabel: View {
    let title: String
    let module: Int
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        HStack(spacing:12) {
            SiteModuleArtwork(module:module)
                .foregroundStyle(colorScheme == .dark ? Color(red: 167/255, green: 220/255, blue: 198/255) : Color(red: 35/255, green: 101/255, blue: 93/255))
                .frame(width:28,height:28)
                .accessibilityHidden(true)
            Text(title).foregroundStyle(.primary)
        }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
    }
}
struct SiteModuleArtwork: View {
    let module: Int
    var body: some View {
        Canvas { context,size in
            var paths: [Path] = []
            let scale = min(size.width,size.height)/24
            let dx = (size.width-24*scale)/2
            let dy = (size.height-24*scale)/2
            func point(_ x:CGFloat,_ y:CGFloat)->CGPoint { CGPoint(x:dx+x*scale,y:dy+y*scale) }
            func line(_ xy:CGFloat...) {
                guard xy.count>=4,xy.count%2==0 else {return}
                var path=Path()
                path.move(to:point(xy[0],xy[1]))
                for i in stride(from:2,to:xy.count,by:2) {path.addLine(to:point(xy[i],xy[i+1]))}
                paths.append(path)
            }
            func rect(_ l:CGFloat,_ t:CGFloat,_ r:CGFloat,_ b:CGFloat) {
                paths.append(Path(roundedRect:CGRect(origin:point(l,t),size:CGSize(width:(r-l)*scale,height:(b-t)*scale)),cornerRadius:1.5*scale))
            }
            func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat) {
                paths.append(Path(ellipseIn:CGRect(origin:point(x-r,y-r),size:CGSize(width:2*r*scale,height:2*r*scale))))
            }
            func arch(_ l:CGFloat,_ t:CGFloat,_ r:CGFloat,_ b:CGFloat) {
                var path=Path()
                path.move(to:point(l,(t+b)/2))
                path.addQuadCurve(to:point(r,(t+b)/2),control:point((l+r)/2,t-(b-t)/2))
                paths.append(path)
            }
            func check(_ x:CGFloat,_ y:CGFloat){line(x,y,x+2,y+2,x+6,y-2)}
            func document(){line(5,3,15,3,19,7,19,21,5,21,5,3);line(15,3,15,7,19,7)}
            switch module {
            case 0:
                circle(9,7,3);arch(3,12,15,23);circle(18,9,2.4);arch(15,13,23,22)
            case 1:
                rect(5,3,19,21)
                for x:CGFloat in [8,15] { for y:CGFloat in [7,11,15] {line(x,y,x+1,y)} }
                line(11,21,11,18,13,18,13,21)
            case 2:
                rect(4,3,20,21);line(8,3,8,21);line(11,8,17,8);line(11,12,17,12);line(11,16,15,16)
            case 4:
                circle(12,12,9);line(12,6,12,12,16,14)
            case 5:
                rect(3,5,21,21);line(7,3,7,7);line(17,3,17,7);line(3,9,21,9);line(6,12,13,12);line(10,16,18,16)
            case 6:
                document();line(8,11,16,11);line(8,15,16,15);line(8,18,12,18)
            case 7:
                document();line(9,12,15,12);line(12,9,12,15);line(9,18,15,18)
            case 8:
                rect(3,4,21,20);line(7,16,7,12);line(12,16,12,8);line(17,16,17,10)
            case 9,12:
                line(12,3,20,6,19,15,16,19,12,22,8,19,5,15,4,6,12,3);check(9,12)
            case 10:
                line(3,7,12,3,21,7,21,17,12,21,3,17,3,7,12,11,21,7);line(12,11,12,21)
            case 16:
                rect(3,4,21,21);line(3,10,21,10);line(3,16,21,16);line(9,4,9,21);line(15,4,15,21)
            case 17:
                line(12,3,22,20,2,20,12,3);line(12,9,12,13);circle(12,16.5,0.5)
            case 15:
                rect(4,3,20,21);check(6,8);line(13,8,17,8);check(6,15);line(13,15,17,15)
            case 11:
                document();check(9,13);line(8,18,16,18)
            case 13:
                line(3,7,3,20,21,20,21,8,12,8,10,5,3,5,3,7);line(7,12,17,12);line(7,16,15,16)
            default:
                line(3,11,12,3,21,11);line(6,10,6,21,18,21,18,10);line(10,21,10,15,14,15,14,21)
            }
            for path in paths {
                context.stroke(path,with:.foreground,style:StrokeStyle(lineWidth:1.65*scale,lineCap:.round,lineJoin:.round))
            }
        }
    }
}
