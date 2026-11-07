import SwiftUI

// An album on the login screen’s cover flow. An editorial pick, not from the API: the first 12 of
// the web landing page’s hero (rezo-web/components/landing/records.ts), in the same order.
struct FeaturedRecord: Identifiable {
    // Apple Music album id.
    let id: String
    let title: String
    let artist: String
    // Where the cover lives on Apple’s artwork server.
    let artPath: String
    // The looping motion artwork, when the label made one.
    let motionPath: String?
    // The cover’s main colour, shown while it loads.
    let color: Color

    // The cover at pixels × pixels: Apple’s artwork server puts the size in the file name.
    func artURL(pixels: Int) -> URL? {
        URL(string: "https://is1-ssl.mzstatic.com/image/thumb/\(artPath)/\(pixels)x\(pixels)bb.jpg")
    }

    // A short, silent, looping video of the cover (HLS).
    var motionURL: URL? {
        motionPath.flatMap { URL(string: "https://mvod.itunes.apple.com/itunes-assets/\($0)_default.m3u8") }
    }
}

extension FeaturedRecord {
    static let all: [FeaturedRecord] = [
        FeaturedRecord(
            id: "6814997249",
            title: "The Life of a Showgirl: The Encore",
            artist: "Taylor Swift",
            artPath: "Music221/v4/a0/dd/fd/a0ddfd72-ee9e-f046-6466-a5dbefc696fa/26UM1IM21436.rgb.jpg",
            motionPath: "HLSVideo211/v4/c9/08/62/c908623f-0968-cf79-355f-a0274fe7b1bf/P1506810150",
            color: Color(hex: 0x2B080C)
        ),
        FeaturedRecord(
            id: "1708308989",
            title: "1989 (Taylor's Version)",
            artist: "Taylor Swift",
            artPath: "Music211/v4/11/a6/80/11a680e6-2e48-08fa-5e87-3f18e838d31f/23UM1IM11868.rgb.jpg",
            motionPath: "HLSMusic126/v4/16/1d/26/161d2636-2015-d16f-ca6d-9836514e421a/P637742511",
            color: Color(hex: 0x9BACB5)
        ),
        FeaturedRecord(
            id: "1750307020",
            title: "Short n' Sweet",
            artist: "Sabrina Carpenter",
            artPath: "Music221/v4/f6/15/d0/f615d0ab-e0c4-575d-907e-1cc084642357/24UMGIM61704.rgb.jpg",
            motionPath: "HLSVideo221/v4/cc/26/52/cc265254-fcef-87f2-1c45-d3af4fd6b289/P899570426",
            color: Color(hex: 0x1B3F90)
        ),
        FeaturedRecord(
            id: "1889992111",
            title: "you seem pretty sad for a girl so in love",
            artist: "Olivia Rodrigo",
            artPath: "Music221/v4/1d/1b/f9/1d1bf9b1-44c6-9a6c-6ffb-c158488c06ce/26UMGIM39303.rgb.jpg",
            motionPath: "HLSVideo221/v4/0e/c2/60/0ec26017-572f-d8f0-d719-8660659e2cf3/P1327731173",
            color: Color(hex: 0x7C939F)
        ),
        FeaturedRecord(
            id: "1895420989",
            title: "petal",
            artist: "Ariana Grande",
            artPath: "Music211/v4/7e/e6/82/7ee682bd-1b17-6adc-be63-b5af1bdff369/26UMGIM51126.rgb.jpg",
            motionPath: "HLSVideo211/v4/4b/a9/9f/4ba99f84-af3a-60d8-ef58-17c2fc550b37/P1388016440",
            color: Color(hex: 0x181818)
        ),
        FeaturedRecord(
            id: "1734980417",
            title: "Radical Optimism",
            artist: "Dua Lipa",
            artPath: "Music211/v4/ed/e8/1c/ede81c4b-593d-913a-cfe4-3b12496f67e5/5021732254870.jpg",
            motionPath: "HLSVideo211/v4/7d/15/d0/7d15d0ea-a376-2fb8-c1dc-0e481f5b63bf/P836739259",
            color: Color(hex: 0x024C5D)
        ),
        FeaturedRecord(
            id: "1499378108",
            title: "After Hours",
            artist: "The Weeknd",
            artPath: "Music125/v4/6f/bc/e6/6fbce6c4-c38c-72d8-4fd0-66cfff32f679/20UMGIM12176.rgb.jpg",
            motionPath: "HLSMusic126/v4/0e/66/6b/0e666b3f-39d8-0339-0708-782988ac96a5/P359476169",
            color: Color(hex: 0x161211)
        ),
        FeaturedRecord(
            id: "1628387909",
            title: "Ctrl (Deluxe)",
            artist: "SZA",
            artPath: "Music211/v4/0f/62/05/0f620515-5166-410e-64ae-5c209e7f6609/196589231000.jpg",
            motionPath: "HLSMusic112/v4/c3/a2/53/c3a2534b-1ef1-fbd9-b0b4-9ba2b9897f6f/P471939709",
            color: Color(hex: 0x081418)
        ),
        FeaturedRecord(
            id: "1630230040",
            title: "Honestly, Nevermind",
            artist: "Drake",
            artPath: "Music122/v4/84/2c/b4/842cb419-243c-b3f4-4da9-b6b980996062/22UMGIM67371.rgb.jpg",
            motionPath: "HLSMusic122/v4/ef/6a/6d/ef6a6dfd-747f-cfe8-e5f9-f4959e9a7242/P468137742",
            color: Color(hex: 0x000000)
        ),
        FeaturedRecord(
            id: "1621119097",
            title: "I NEVER LIKED YOU",
            artist: "Future",
            artPath: "Music122/v4/65/f2/06/65f2067b-a8ea-239c-c219-8e0f0282dcea/196589073693.jpg",
            motionPath: "HLSMusic122/v4/a0/48/6b/a0486b09-0bc7-8198-42e0-7ed02f7fbcda/P471733907",
            color: Color(hex: 0x311911)
        ),
        FeaturedRecord(
            id: "1622045624",
            title: "Un Verano Sin Ti",
            artist: "Bad Bunny",
            artPath: "Music112/v4/3e/04/eb/3e04ebf6-370f-f59d-ec84-2c2643db92f1/196626945068.jpg",
            motionPath: "HLSMusic122/v4/27/44/74/274474e1-1b95-d564-787a-313d75b6f301/P471734795",
            color: Color(hex: 0xFF6100)
        ),
        FeaturedRecord(
            id: "1820264137",
            title: "KPop Demon Hunters (Soundtrack from the Netflix Film)",
            artist: "KPop Demon Hunters Cast, HUNTR/X & Saja Boys",
            artPath: "Music211/v4/e1/15/42/e1154273-8ecd-5702-e6e6-597f28001681/25UMGIM82363.rgb.jpg",
            motionPath: "HLSVideo211/v4/0d/a4/00/0da40042-5b7f-f634-d133-4d5c393b4a3b/P1143969915",
            color: Color(hex: 0xBBBDEF)
        ),
    ]
}
