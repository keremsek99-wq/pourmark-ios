import SwiftUI

/// A small isometric schematic. It illustrates the selected solid, never a cut plan.
struct PourSketch: View {
    let shape: PourShape
    var body: some View {
        Canvas { context, size in
            var grid = Path()
            for x in stride(from: CGFloat.zero, through: size.width, by: 18) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat.zero, through: size.height, by: 18) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(.white.opacity(0.10)), lineWidth: 0.6)
            let s = min(size.width / 170, size.height / 112)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: s, y: s)
            let copper = Color(red: 0.98, green: 0.42, blue: 0.20)
            if shape == .column {
                let top = CGRect(x: -30, y: -49, width: 60, height: 22)
                let base = top.offsetBy(dx: 0, dy: 76)
                var wall = Path()
                wall.move(to: CGPoint(x: -30, y: -38))
                wall.addLine(to: CGPoint(x: -30, y: 38))
                wall.addCurve(to: CGPoint(x: 30, y: 38),
                              control1: CGPoint(x: -30, y: 53), control2: CGPoint(x: 30, y: 53))
                wall.addLine(to: CGPoint(x: 30, y: -38))
                context.fill(wall, with: .color(Color.planInk))
                context.stroke(wall, with: .color(.white), lineWidth: 1.3)
                context.stroke(Path(ellipseIn: base), with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
                context.fill(Path(ellipseIn: top), with: .color(copper))
                context.stroke(Path(ellipseIn: top), with: .color(.white), lineWidth: 1.2)
                return
            }
            func point(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CGPoint {
                CGPoint(x: x - y, y: (x + y) * 0.42 - z)
            }
            func face(_ points: [CGPoint]) -> Path {
                var path = Path()
                path.addLines(points)
                path.closeSubpath()
                return path
            }
            let n = shape == .stairs ? 4 : 1
            let width: CGFloat = shape == .slab ? 44 : (shape == .stairs ? 34 : (shape == .curb ? 12 : 24))
            let height: CGFloat = shape == .slab ? 13 : (shape == .footing ? 29 : (shape == .curb ? 20 : 48))
            let length: CGFloat = shape == .stairs ? 76 : 98
            for i in 0..<n {
                let x = -length / 2 + length * CGFloat(i) / CGFloat(n)
                let xx = x + length / CGFloat(n)
                let y = -width / 2, yy = width / 2, z = -height / 2
                let h = z + height * CGFloat(n - i) / CGFloat(n)
                let roof = face([point(x,y,h),point(xx,y,h),point(xx,yy,h),point(x,yy,h)])
                let front = face([point(x,yy,h),point(xx,yy,h),point(xx,yy,z),point(x,yy,z)])
                let right = face([point(xx,y,h),point(xx,yy,h),point(xx,yy,z),point(xx,y,z)])
                for (path, paint) in [(front, Color.planInk), (right, Color(red: 0.23, green: 0.39, blue: 0.39)), (roof, copper)] {
                    context.fill(path, with: .color(paint))
                    context.stroke(path, with: .color(.white), lineWidth: 1.1)
                }
            }
        }.accessibilityHidden(true)
    }
}
