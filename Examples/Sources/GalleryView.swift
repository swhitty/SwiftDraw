//
//  GalleryView.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 19/2/25.
//  Copyright 2019 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

import SwiftDraw
import SwiftUI

struct GalleryView: View {

    var images = [
        "thats-no-moon.svg",
        "heliocentric.svg",
        "p5.js.svg",
        "every-grain.svg",
        "avocado.svg",
        "angry.svg",
        "ogre.svg",
        "monkey.svg",
        "fuji.svg",
        "dish.svg",
        "mouth-open.svg",
        "sleepy.svg",
        "smile.svg",
        "snake.svg",
        "star-struck.svg",
        "worried.svg",
        "yawning.svg",
        "alert.svg",
        "effigy.svg",
        "d10.svg",
        "mathjax-latex.svg",
        "stylesheet-multiple.svg",
    ]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 20) {
                SVGView("spider.svg", bundle: .samples)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()

                AsyncSVGView(
                    url: URL(
                        string:
                            "https://raw.githubusercontent.com/swhitty/SwiftDraw/refs/heads/main/Samples.bundle/spider.svg"
                    )
                )
                .resizable()
                .scaledToFit()

                SVGView("font-mapping.svg", bundle: .samples, fonts: .samples)
                    .resizable()
                    .scaledToFit()
                    .padding([.leading, .trailing], 10)

                ForEach(images, id: \.self) { image in
                    SVGView(image, bundle: .samples)
                        .resizable()
                        .scaledToFit()
                        .padding([.leading, .trailing], 10)
                }
            }
            .background(Color.white)
            .foregroundStyle(
                LinearGradient(
                    colors: [.blue, .purple],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
    }
}

extension SVGFonts {
    /// Fonts from Samples.bundle for the families font-mapping.svg asks for
    static let samples = SVGFonts([
        .sansSerif: [.resource("fonts/Silkscreen-Regular.ttf", in: .samples)],
        .cursive: [.resource("fonts/PlaywriteUSTradGuides-Regular.woff2", in: .samples)],
        .name("Brand"): [.family(.cursive)],
    ])
}

extension Bundle {
    static let samples: Bundle = {
        let url = Bundle.main.url(forResource: "Samples.bundle", withExtension: nil)!
        return Bundle(url: url)!
    }()
}
