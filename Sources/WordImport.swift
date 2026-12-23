import Foundation
import Compression

/// Read the main DOCX XML member without extracting arbitrary files to disk.
enum WordImport {
    private static let maximum = 5 * 1024 * 1024
    static func text(_ archive: Data) throws -> String {
        guard archive.count <= 20*1024*1024, archive.count >= 22 else { throw CocoaError(.fileReadCorruptFile) }
        let bytes = [UInt8](archive)
        func u16(_ i: Int) -> Int? {
            guard i >= 0 && i <= bytes.count-2 else { return nil }
            return Int(bytes[i]) | Int(bytes[i+1])<<8
        }
        func u32(_ i: Int) -> Int? {
            guard i >= 0 && i <= bytes.count-4 else { return nil }
            return Int(bytes[i]) | Int(bytes[i+1])<<8 | Int(bytes[i+2])<<16 | Int(bytes[i+3])<<24
        }
        let bottom = max(0,bytes.count-65_557)
        guard let eocd = stride(from:bytes.count-22,through:bottom,by:-1).first(where:{u32($0)==0x06054b50 && ($0+22+(u16($0+20) ?? -1))==bytes.count}),
              u16(eocd+4)==0, u16(eocd+6)==0,
              let count=u16(eocd+10),count<=2000,
              let offset=u32(eocd+16),let size=u32(eocd+12),offset<=eocd,size<=eocd-offset
        else { throw CocoaError(.fileReadCorruptFile) }
        var index=offset
        var xml: Data?
        for _ in 0..<count {
            guard index<=eocd-46,u32(index)==0x02014b50,
                  let flags=u16(index+8),let method=u16(index+10),let compressed=u32(index+20),let uncompressed=u32(index+24),
                  let nameLength=u16(index+28),let extra=u16(index+30),let comment=u16(index+32),let local=u32(index+42),
                  nameLength+extra+comment<=eocd-index-46 else { throw CocoaError(.fileReadCorruptFile) }
            let name=String(decoding:bytes[(index+46)..<(index+46+nameLength)],as:UTF8.self)
            index += 46+nameLength+extra+comment
            guard name=="word/document.xml" else {continue}
            guard xml==nil,(flags&1)==0,(method==0 || method==8),uncompressed>0,uncompressed<=maximum,
                  compressed>0,compressed<=archive.count,local<=archive.count-30,u32(local)==0x04034b50,
                  let fileLen=u16(local+26),let localExtra=u16(local+28)
            else {throw CocoaError(.fileReadCorruptFile)}
            let dataStart=local+30+fileLen+localExtra
            guard dataStart<=bytes.count,compressed<=bytes.count-dataStart else {throw CocoaError(.fileReadCorruptFile)}
            let source=Array(bytes[dataStart..<(dataStart+compressed)])
            if method==0 {
                guard compressed==uncompressed else {throw CocoaError(.fileReadCorruptFile)}
                xml=Data(source)
            } else {
                var out=[UInt8](repeating:0,count:uncompressed)
                let written=out.withUnsafeMutableBufferPointer { destination in
                    source.withUnsafeBufferPointer { input in
                        compression_decode_buffer(destination.baseAddress!,uncompressed,input.baseAddress!,compressed,nil,COMPRESSION_ZLIB)
                    }
                }
                guard written==uncompressed else {throw CocoaError(.fileReadCorruptFile)}
                xml=Data(out)
            }
        }
        guard let xml else {throw CocoaError(.fileReadCorruptFile)}
        // DTDs/entities are unnecessary for OOXML and not accepted.
        guard let utf8=String(data:xml,encoding:.utf8), !utf8.localizedCaseInsensitiveContains("<!DOCTYPE"), !utf8.localizedCaseInsensitiveContains("<!ENTITY") else {throw CocoaError(.fileReadCorruptFile)}
        let parser=XMLParser(data:xml)
        parser.shouldResolveExternalEntities=false
        let handler=Parser()
        parser.delegate=handler
        guard parser.parse(),!handler.output.isEmpty else {throw CocoaError(.fileReadCorruptFile)}
        return handler.output
    }
    private final class Parser:NSObject,XMLParserDelegate {
        var output=""
        private var reading=false
        func parser(_ parser:XMLParser,didStartElement elementName:String,namespaceURI:String?,qualifiedName:String?,attributes attributeDict:[String:String]){
            if elementName=="w:t"{reading=true}
            if elementName=="w:tab"{output+="\t"}
            if elementName=="w:br"{output+="\n"}
        }
        func parser(_ parser:XMLParser,foundCharacters string:String){if reading{output+=string}}
        func parser(_ parser:XMLParser,didEndElement elementName:String,namespaceURI:String?,qualifiedName:String?){
            if elementName=="w:t"{reading=false}
            if elementName=="w:p"{output+="\n"}
        }
    }
}
