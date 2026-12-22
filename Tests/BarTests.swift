// swiftc Bar.swift Tests/BarTests.swift -o .build/test-bars && .build/test-bars
@main struct BarTests {
    static func main() {
        let six=Bar(start:35.06,num:6,den:4,flag:"")
        let next=Bar(start:38.38,num:4,den:4,flag:"")
        var map=[six,next]
        let pieces=six.split(before:3,end:next.start)!
        map.replaceSubrange(0...0,with:pieces)
        assert(map.map(\.meter)==["2/4","4/4","4/4"])
        assert(map[0].start==six.start && map[2]==next)
        assert(abs(map[1].start-36.1666666667)<1e-9)
        assert(map.mergedPair(at:0)==six)
        assert(map.mergedPair(at:-1)==nil && map.mergedPair(at:2)==nil)
        assert(six.split(before:1,end:40)==nil && six.split(before:7,end:40)==nil)
        assert(six.split(before:6,end:40)?.last?.num==1)
        assert([six,Bar(start:40,num:4,den:8,flag:"")].mergedPair(at:0)==nil)
        assert([six,Bar(start:40,num:27,den:4,flag:"")].mergedPair(at:0)==nil)
        print("Bar split, timing and merge checks passed")
    }
}
