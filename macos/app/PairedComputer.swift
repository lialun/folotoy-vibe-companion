import Foundation

struct PairedComputer:Identifiable,Equatable {
    let id:String
    var name:String,alerts:Bool,current:Bool
    var title:String {name.isEmpty ? "电脑 · "+id.suffix(4).uppercased():name}
    static func parse(_ body:[String:Any])->([Self],String)? {
        guard let revision=body["revision"] as? String,revision.range(of:"^[0-9a-f]{16}$",options:.regularExpression) != nil,
              let values=body["computers"] as? [[String:Any]],values.count<=4 else{return nil}
        var rows:[Self]=[],ids=Set<String>()
        for value in values {
            guard let id=value["client"] as? String,UUID(uuidString:id) != nil,ids.insert(id).inserted,
                  let name=value["name"] as? String,name.utf8.count<=48,
                  let alerts=value["alerts"] as? Bool,let current=value["current"] as? Bool else{return nil}
            rows.append(Self(id:id,name:name,alerts:alerts,current:current))
        }
        guard rows.filter({$0.current}).count<=1 else{return nil}
        return (rows,revision)
    }
    static func validName(_ name:String)->Bool {
        !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.utf8.count<=48 &&
        !name.unicodeScalars.contains{CharacterSet.controlCharacters.contains($0) || $0.value==0x2028 || $0.value==0x2029}
    }
    static func localName()->String {
        let name=Host.current().localizedName ?? "Mac"
        var result=""
        for char in name where !char.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) {
            if (result+String(char)).utf8.count>48 {break};result.append(char)
        }
        return validName(result) ? result:"Mac"
    }
    static func label(_ name:String)->String {
        let latin=name.applyingTransform(.toLatin,reverse:false)?.applyingTransform(.stripDiacritics,reverse:false) ?? name
        let ascii=String(latin.unicodeScalars.filter{$0.value>=32 && $0.value<=126}.prefix(24)).trimmingCharacters(in:.whitespaces)
        return ascii.isEmpty ? "Mac":ascii
    }
}
