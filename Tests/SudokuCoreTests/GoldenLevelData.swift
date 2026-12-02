import Foundation

/// Baked goldens for `GoldenLevelTests` (teach E0a).
///
/// Captured from the Core job log of CI run 46859783666 (`logs-core/swift-test.log`)
/// against commit 53846eefb59c39f3103e091396228c0538ccf51e. The log contains exactly
/// `[golden] sample-count 54` and `[golden] rollup-count 8`, and no `missing` lines.
/// Each table entry is the text after `[golden] sample ` or `[golden] rollup `, copied
/// verbatim. Never type, edit or guess a value by hand.
enum GoldenLevelData {
    static let baked: Bool = true

    /// "<label> fp=0x<16 hex> level=<n> solved=<bool> counts=<c1,c2,...> inBand=<bool>", one per sample.
    static let sampleLines: [String] = [
        "classic/easy/1 fp=0xdfce8dd2c4554e0d level=1 solved=true counts=0,7,0,0,0,0,0,0 inBand=true",
        "classic/easy/2 fp=0xbe3cb547b25e4248 level=1 solved=true counts=0,5,0,0,0,0,0,0 inBand=true",
        "classic/easy/150 fp=0xe65031a211645f81 level=1 solved=true counts=0,9,0,0,0,0,0,0 inBand=true",
        "classic/easy/300 fp=0x292f8184bf8dcf7e level=1 solved=true counts=0,4,0,0,0,0,0,0 inBand=true",
        "classic/medium/1 fp=0xe93b7430b486fd95 level=2 solved=true counts=0,7,1,0,0,0,0,0 inBand=true",
        "classic/medium/2 fp=0x08a63e7e9db4ad8c level=2 solved=true counts=0,7,1,0,0,0,0,0 inBand=true",
        "classic/medium/150 fp=0x6a59e31f0d89c180 level=2 solved=true counts=0,7,1,0,0,0,0,0 inBand=true",
        "classic/medium/300 fp=0xbde8cc561c24a77e level=2 solved=true counts=0,10,1,0,0,0,0,0 inBand=true",
        "classic/hard/1 fp=0x110b3f1bd706c1ed level=3 solved=true counts=0,6,4,4,0,0,0,0 inBand=true",
        "classic/hard/2 fp=0xbf61abcd7fa8e2ad level=3 solved=true counts=0,8,7,2,0,0,0,0 inBand=true",
        "classic/hard/150 fp=0xe66cb23e2967d1e0 level=4 solved=true counts=0,6,4,0,2,0,0,0 inBand=true",
        "classic/hard/300 fp=0x06380f859d3e8c19 level=3 solved=true counts=0,9,2,2,0,0,0,0 inBand=true",
        "classic/expert/1 fp=0xc5d5c459eda8689b level=7 solved=false counts=0,0,1,4,3,0,0,0 inBand=true",
        "classic/expert/2 fp=0xb708a61add9276b6 level=7 solved=false counts=0,0,2,5,0,0,0,0 inBand=true",
        "classic/expert/150 fp=0x2bf9a847adf26843 level=7 solved=false counts=0,5,1,1,3,0,0,0 inBand=true",
        "classic/expert/300 fp=0x157e9d159e94004e level=7 solved=false counts=0,0,1,4,0,0,0,0 inBand=true",
        "killer/easy/1 fp=0xe76dd903725e1e44 level=2 solved=true counts=0,20,1,0,0,0,0 inBand=true",
        "killer/easy/2 fp=0xd86172906c0a5151 level=2 solved=true counts=0,12,1,0,0,0,0 inBand=true",
        "killer/easy/150 fp=0x283769edc4c0c695 level=2 solved=true counts=0,20,1,0,0,0,0 inBand=true",
        "killer/easy/300 fp=0x02ff7965618732c8 level=2 solved=true counts=0,25,3,0,0,0,0 inBand=true",
        "killer/medium/1 fp=0xce03828318c477df level=3 solved=true counts=0,25,8,2,0,0,0 inBand=true",
        "killer/medium/2 fp=0x2c3e6d71f9a28b37 level=3 solved=true counts=0,28,5,2,0,0,0 inBand=true",
        "killer/medium/150 fp=0x43e5093246215a9c level=3 solved=true counts=0,33,6,1,0,0,0 inBand=true",
        "killer/medium/300 fp=0x47201c85077d64c5 level=3 solved=true counts=0,30,6,4,0,0,0 inBand=true",
        "killer/hard/1 fp=0xb7564e226210d777 level=4 solved=true counts=0,37,5,7,3,0,0 inBand=true",
        "killer/hard/2 fp=0x10c656d8b73f7d91 level=4 solved=true counts=0,36,9,6,8,0,0 inBand=true",
        "killer/hard/150 fp=0x486300d64b8e4953 level=4 solved=true counts=0,39,4,14,14,0,0 inBand=true",
        "killer/hard/300 fp=0x595983502c68b3b6 level=4 solved=true counts=0,27,8,9,12,0,0 inBand=true",
        "killer/expert/1 fp=0x9a5ae366b7be03b7 level=5 solved=true counts=0,38,9,9,4,2,0 inBand=true",
        "killer/expert/2 fp=0x5012bea4ebc2fbcd level=6 solved=false counts=0,18,1,10,16,0,0 inBand=true",
        "killer/expert/150 fp=0x9f984efb03796fd1 level=5 solved=true counts=0,28,9,9,13,1,0 inBand=true",
        "killer/expert/300 fp=0xad69d86b1b5e9a44 level=6 solved=false counts=0,2,0,4,6,0,0 inBand=true",
        "classic/easy/inf-1 fp=0xbd98b6b0babd3330 level=1 solved=true counts=0,8,0,0,0,0,0,0 inBand=true",
        "classic/easy/inf-2 fp=0x44a24d87135cee24 level=1 solved=true counts=0,5,0,0,0,0,0,0 inBand=true",
        "classic/medium/inf-1 fp=0xa8569444560320c0 level=2 solved=true counts=0,6,1,0,0,0,0,0 inBand=true",
        "classic/medium/inf-2 fp=0xa33142a282f15e43 level=2 solved=true counts=0,7,1,0,0,0,0,0 inBand=true",
        "classic/hard/inf-1 fp=0x406123817ad8456c level=3 solved=true counts=0,9,4,3,0,0,0,0 inBand=true",
        "classic/hard/inf-2 fp=0x7c695cf24c17ebcb level=4 solved=true counts=0,6,5,3,2,0,0,0 inBand=true",
        "classic/expert/inf-1 fp=0xe2d73b3b2be409f2 level=7 solved=false counts=0,6,2,1,0,0,0,0 inBand=true",
        "classic/expert/inf-2 fp=0x3694801f8d82265c level=7 solved=false counts=0,1,3,2,0,0,0,0 inBand=true",
        "killer/easy/inf-1 fp=0x60be3217d49c6464 level=2 solved=true counts=0,23,2,0,0,0,0 inBand=true",
        "killer/easy/inf-2 fp=0xd80dd384a1441b3f level=1 solved=true counts=0,23,0,0,0,0,0 inBand=true",
        "killer/medium/inf-1 fp=0xf50fdfbe23ac1613 level=3 solved=true counts=0,29,6,3,0,0,0 inBand=true",
        "killer/medium/inf-2 fp=0x42027c7aab106838 level=3 solved=true counts=0,31,3,3,0,0,0 inBand=true",
        "killer/hard/inf-1 fp=0x6227e1ef872cd278 level=4 solved=true counts=0,39,6,11,9,0,0 inBand=true",
        "killer/hard/inf-2 fp=0x20ec28008388d6f5 level=4 solved=true counts=0,40,8,10,11,0,0 inBand=true",
        "killer/expert/inf-1 fp=0xf0d13d14cc7a3037 level=6 solved=false counts=0,18,6,11,17,0,0 inBand=true",
        "killer/expert/inf-2 fp=0x5cf21160bb422ea2 level=6 solved=false counts=0,2,0,3,6,0,0 inBand=true",
        "classic/custom-c32-t1/1 fp=0x5974eacaf44014f1 level=1 solved=true counts=0,8,0,0,0,0,0,0 inBand=true",
        "classic/custom-c32-t4/1 fp=0x12281fd911a832c6 level=3 solved=true counts=0,8,1,1,0,0,0,0 inBand=true",
        "classic/custom-c32-t6/1 fp=0x3218c02f1da0b077 level=1 solved=true counts=0,5,0,0,0,0,0,0 inBand=true",
        "classic/custom-c32-t7/1 fp=0xda66c55ca2331ebe level=2 solved=true counts=0,11,1,0,0,0,0,0 inBand=true",
        "killer/custom-m2-g0/1 fp=0x87a8fa8a05018243 level=1 solved=true counts=0,21,0,0,0,0,0 inBand=true",
        "killer/custom-m5-g0/1 fp=0x9c6bd0cc92acc05c level=3 solved=true counts=0,27,7,3,0,0,0 inBand=true",
    ]

    /// "<mode>/<preset> hash=0x<16 hex>", one per (mode, preset).
    static let rollupLines: [String] = [
        "classic/easy hash=0x77f1c4874e15bfcb",
        "classic/medium hash=0x7567799fb24e5de0",
        "classic/hard hash=0xb246623179cb6e52",
        "classic/expert hash=0x7a695de2388c6f26",
        "killer/easy hash=0xee255da379eb318c",
        "killer/medium hash=0x3b31bf3b9912822a",
        "killer/hard hash=0xfc9702e05eae503b",
        "killer/expert hash=0x9f318cff4e13ad3f",
    ]
}
