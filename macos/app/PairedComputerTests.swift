import Foundation

enum PairedComputerTests {
    static func run(_ check:(Bool,String)->Void) {
        check(PairedComputer.validName("工作 Mac") && !PairedComputer.validName("bad\nname"),"computer names retain Unicode and reject controls")
        check(!PairedComputer.validName(String(repeating:"中",count:17)) && PairedComputer.validName(String(repeating:"中",count:16)),"computer name byte budget never truncates UTF-8")
        let label=PairedComputer.label("工作 MacBook Pro")
        check(!label.isEmpty && label.utf8.count<=24 && label.unicodeScalars.allSatisfy{$0.value>=32 && $0.value<=126},"device label has explicit font-compatible fallback")
        let id="11111111-1111-1111-1111-111111111111"
        let row:[String:Any]=["client":id,"name":"工作 Mac","alerts":false,"current":true]
        let response:[String:Any]=["revision":"1234567890abcdef","computers":[row]]
        check(PairedComputer.parse(response)?.0.first?.alerts==false,"device acknowledgement is authoritative for switches")
        check(PairedComputer.parse(["revision":"bad","computers":[row]])==nil,"malformed revision rejected")
        check(PairedComputer.parse(["revision":"1234567890abcdef","computers":[row,row]])==nil,"duplicate computer identities rejected")
    }
}
