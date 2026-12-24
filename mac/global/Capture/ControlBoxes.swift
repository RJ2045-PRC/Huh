import AppKit

// Find compact controls that Vision's document-scale rectangle detector skips.
// Work at display resolution, matching opposite edges before accepting a box.
// Never infer text, source information or actions from a visual boundary.
enum ControlBoxes {
    private struct Edge { let left:Int,right:Int,y:Int,sign:Int }
    static func detect(_ image:CGImage,size:CGSize)->[CGRect] {
        guard size.width>=18,size.height>=12,size.width.isFinite,size.height.isFinite else { return [] }
        let scale=min(1,2400/size.width,1600/size.height)
        let w=Int((size.width*scale).rounded()),h=Int((size.height*scale).rounded())
        guard w>16,h>12,let context=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,
            bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue),
              let data=context.data else { return [] }
        context.interpolationQuality = .medium
        context.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        let p=data.assumingMemoryBound(to:UInt8.self)
        var buckets=[[Edge]](repeating:[],count:w/8+1)
        var boxes=[CGRect]()
        // Rounded corners can shorten either horizontal edge. Require a straight
        // vertical segment on BOTH sides, including on low-contrast dark buttons.
        func side(_ x:Int,_ dir:Int,_ a:Int,_ b:Int,_ sign:Int)->Int? {
            var best=0,found:Int?
            let skip=min(8,(b-a)/5)
            for offset in -2...min(12,(b-a)/2) {
                let col=x+offset*dir
                guard col>0,col<w else { continue }
                var count=0
                for row in (a+skip)..<(b-skip) {
                    let i=row*w+col
                    if (Int(p[i])-Int(p[i-1])) * -dir * sign >= 7 { count+=1 }
                }
                if count>best { best=count; found=col }
            }
            if best>=max(5,(b-a-2*skip)/2) { return found }
            // A pill has no straight vertical side. Its opposing arcs must
            // still cross the same narrow band around the horizontal centre.
            let radius=(b-a)/2
            guard (9...21).contains(radius) else { return nil }
            var arc=[Int]()
            for row in ((a+b)/2-4)...((a+b)/2+4) {
                for offset in stride(from:radius+1,through:2,by:-1) {
                    let col=x+offset*dir
                    guard col>0,col<w else { continue }
                    let i=row*w+col
                    if (Int(p[i])-Int(p[i-1])) * -dir * sign >= 7 { arc.append(col);break }
                }
            }
            guard arc.count>=7,arc.max()!-arc.min()!<=3 else { return nil }
            return arc.sorted()[arc.count/2]
        }
        func match(_ edge:Edge) {
            let k=edge.left/8
            for b in max(0,k-1)...min(buckets.count-1,k+1) {
                for top in buckets[b].reversed() {
                    let height=edge.y-top.y
                    if height>210 { break }
                    guard height>=12,top.sign == -edge.sign,
                          abs(top.left-edge.left)<=5,abs(top.right-edge.right)<=5,
                          let x=side(min(top.left,edge.left),-1,top.y,edge.y,top.sign),
                          let end=side(max(top.right,edge.right),1,top.y,edge.y,top.sign),
                          end-x>=16 else { continue }
                    let rect=CGRect(x:CGFloat(x)*size.width/CGFloat(w),y:CGFloat(top.y)*size.height/CGFloat(h),
                                    width:CGFloat(end-x)*size.width/CGFloat(w),height:CGFloat(height)*size.height/CGFloat(h))
                    if !boxes.suffix(30).contains(where:{ near($0,rect) }) { boxes.append(rect) }
                    return
                }
            }
        }
        for y in 1..<h {
            var start=0,sign=0
            for x in 0...w {
                let i=y*w+x
                let d=x<w ? Int(p[i])-Int(p[i-w]) : 0
                let next=d >= 7 ? 1 : d <= -7 ? -1 : 0
                if sign==next { continue }
                if sign != 0,x-start>=12,x-start<=900 {
                    let edge=Edge(left:start,right:x,y:y,sign:sign)
                    match(edge)
                    buckets[start/8].append(edge)
                    if boxes.count>=400 { return boxes }
                }
                start=x;sign=next
            }
        }
        // Segmented buttons share a single outside edge. A selected segment
        // exposes an interior colour step, including through the top/bottom padding.
        var parts=[CGRect]()
        for box in boxes where box.width>=100 && box.height>=19 && box.height<=34 {
            let x=Int((box.minX*scale).rounded()),end=Int((box.maxX*scale).rounded())
            let y=Int((box.minY*scale).rounded()),bottom=Int((box.maxY*scale).rounded())
            guard end-x>=75,bottom-y>=16,x>=0,end<w,y>=0,bottom<h else { continue }
            var edges=[x]
            for col in (x+25)..<(end-24) {
                let top=Int(p[(y+3)*w+col])-Int(p[(y+3)*w+col-1])
                let base=Int(p[(bottom-4)*w+col])-Int(p[(bottom-4)*w+col-1])
                guard abs(top)>=9,top*base>0,col-edges.last!>=24 else { continue }
                var strong=0
                for row in (y+2)..<(bottom-2) where abs(Int(p[row*w+col])-Int(p[row*w+col-1]))>=8 { strong+=1 }
                if strong*3>(bottom-y)*2 { edges.append(col) }
            }
            guard edges.count>1 else { continue }
            edges.append(end)
            let widths=zip(edges,edges.dropFirst()).map { $1-$0 }
            guard widths.max()!<=widths.min()!*3/2 else { continue }
            for (i,width) in widths.enumerated() {
                parts.append(CGRect(x:CGFloat(edges[i])/scale,y:box.minY,width:CGFloat(width)/scale,height:box.height))
            }
        }
        return boxes + parts + VisualLayout.symbols(p,width:w,height:h,size:size)
    }
    static func near(_ a:CGRect,_ b:CGRect)->Bool {
        abs(a.minX-b.minX)<=2 && abs(a.minY-b.minY)<=2 && abs(a.maxX-b.maxX)<=2 && abs(a.maxY-b.maxY)<=2
    }
}
