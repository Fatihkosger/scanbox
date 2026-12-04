import Foundation

/// Builds a real .xlsx workbook (Office Open XML) without third-party dependencies.
enum ExcelExporter {
    struct Column {
        let title: String
        let width: Double
    }

    static func workbook(devices: [DiscoveredDevice], notes: [String: String], title: String, date: Date) -> Data {
        let columns: [Column] = [
            Column(title: String(localized: "Status"), width: 11),
            Column(title: String(localized: "Type"), width: 16),
            Column(title: String(localized: "Name"), width: 28),
            Column(title: String(localized: "IP"), width: 16),
            Column(title: String(localized: "Manufacturer"), width: 28),
            Column(title: String(localized: "MAC Address"), width: 19),
            Column(title: String(localized: "Open Ports"), width: 40),
            Column(title: String(localized: "Web Links"), width: 34),
            Column(title: String(localized: "Model"), width: 22),
            Column(title: String(localized: "Note"), width: 40)
        ]

        var rows: [[String]] = []
        for device in devices.sorted(by: { $0.ip < $1.ip }) {
            rows.append([
                device.isOnline ? String(localized: "Online") : String(localized: "Offline"),
                device.kind.label,
                device.displayName,
                device.ipString,
                device.vendorDisplay,
                device.mac?.uppercased() ?? "",
                device.openPorts.map { "\($0.port) \($0.name)" }.joined(separator: ", "),
                device.webServices.compactMap { $0.url(host: device.ipString)?.absoluteString }.joined(separator: "\n"),
                device.model ?? device.upnpModel ?? "",
                notes[device.noteKey] ?? ""
            ])
        }

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let heading = "Scanbox — \(title) — \(formatter.string(from: date))"

        var zip = ZipWriter()
        zip.add("[Content_Types].xml", contentTypes)
        zip.add("_rels/.rels", rootRels)
        zip.add("docProps/app.xml", appProps)
        zip.add("docProps/core.xml", coreProps(date: date))
        zip.add("xl/workbook.xml", workbookXML)
        zip.add("xl/_rels/workbook.xml.rels", workbookRels)
        zip.add("xl/styles.xml", stylesXML)
        zip.add("xl/worksheets/sheet1.xml", sheetXML(heading: heading, columns: columns, rows: rows))
        return zip.finish()
    }

    // MARK: - Sheet

    static func columnName(_ index: Int) -> String {
        var n = index + 1
        var name = ""
        while n > 0 {
            let r = (n - 1) % 26
            name = String(UnicodeScalar(65 + r)!) + name
            n = (n - 1) / 26
        }
        return name
    }

    private static func sheetXML(heading: String, columns: [Column], rows: [[String]]) -> String {
        let lastColumn = columnName(columns.count - 1)
        let lastRow = rows.count + 2
        var xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <dimension ref="A1:\(lastColumn)\(lastRow)"/>
        <sheetViews><sheetView workbookViewId="0"><pane ySplit="2" topLeftCell="A3" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>
        <sheetFormatPr defaultRowHeight="15"/>
        <cols>
        """
        for (i, column) in columns.enumerated() {
            xml += "<col min=\"\(i + 1)\" max=\"\(i + 1)\" width=\"\(column.width)\" customWidth=\"1\"/>"
        }
        xml += "</cols><sheetData>"
        xml += "<row r=\"1\" ht=\"22\" customHeight=\"1\">\(cell("A1", heading, style: 1))</row>"
        xml += "<row r=\"2\">"
        for (i, column) in columns.enumerated() { xml += cell("\(columnName(i))2", column.title, style: 2) }
        xml += "</row>"
        for (r, row) in rows.enumerated() {
            let rowNumber = r + 3
            xml += "<row r=\"\(rowNumber)\">"
            for (i, value) in row.enumerated() {
                let style = i == 0 ? (value == String(localized: "Online") ? 4 : 5) : 3
                xml += cell("\(columnName(i))\(rowNumber)", value, style: style)
            }
            xml += "</row>"
        }
        xml += "</sheetData>"
        xml += "<mergeCells count=\"1\"><mergeCell ref=\"A1:\(lastColumn)1\"/></mergeCells>"
        if !rows.isEmpty { xml += "<autoFilter ref=\"A2:\(lastColumn)\(lastRow)\"/>" }
        xml += "<pageMargins left=\"0.5\" right=\"0.5\" top=\"0.75\" bottom=\"0.75\" header=\"0.3\" footer=\"0.3\"/>"
        xml += "<pageSetup orientation=\"landscape\" fitToWidth=\"1\" fitToHeight=\"0\"/>"
        xml += "</worksheet>"
        return xml
    }

    private static func cell(_ ref: String, _ value: String, style: Int) -> String {
        if value.isEmpty { return "<c r=\"\(ref)\" s=\"\(style)\"/>" }
        return "<c r=\"\(ref)\" s=\"\(style)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escape(value))</t></is></c>"
    }

    static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\n", "\t": result.unicodeScalars.append(scalar)
            default:
                // Drop control characters that are invalid in XML 1.0.
                if scalar.value < 0x20 { continue }
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    // MARK: - Package parts

    private static let contentTypes = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
    <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
    <Default Extension="xml" ContentType="application/xml"/>
    <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
    <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
    <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
    <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
    <Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>
    </Types>
    """

    private static let rootRels = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
    <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>
    <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>
    </Relationships>
    """

    private static let appProps = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties"><Application>Scanbox</Application></Properties>
    """

    private static func coreProps(date: Date) -> String {
        let iso = ISO8601DateFormatter().string(from: date)
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
        <dc:title>Scanbox</dc:title><dc:creator>Scanbox</dc:creator>
        <dcterms:created xsi:type="dcterms:W3CDTF">\(iso)</dcterms:created>
        </cp:coreProperties>
        """
    }

    private static let workbookXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
    <sheets><sheet name="Scanbox" sheetId="1" r:id="rId1"/></sheets>
    </workbook>
    """

    private static let workbookRels = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
    <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
    <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
    </Relationships>
    """

    /// Styles: 0 default, 1 heading, 2 header row, 3 body (wrap, top), 4 online, 5 offline.
    private static let stylesXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
    <fonts count="5">
    <font><sz val="11"/><name val="Calibri"/><family val="2"/></font>
    <font><b/><sz val="14"/><color rgb="FF1F2937"/><name val="Calibri"/><family val="2"/></font>
    <font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/><family val="2"/></font>
    <font><b/><sz val="11"/><color rgb="FF15803D"/><name val="Calibri"/><family val="2"/></font>
    <font><sz val="11"/><color rgb="FF6B7280"/><name val="Calibri"/><family val="2"/></font>
    </fonts>
    <fills count="3">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF2563EB"/><bgColor indexed="64"/></patternFill></fill>
    </fills>
    <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border><left/><right/><top/><bottom style="thin"><color rgb="FFE5E7EB"/></bottom><diagonal/></border>
    </borders>
    <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
    <cellXfs count="6">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
    <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="0" fontId="2" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment vertical="center"/></xf>
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="3" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment vertical="top"/></xf>
    <xf numFmtId="0" fontId="4" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1" applyAlignment="1"><alignment vertical="top"/></xf>
    </cellXfs>
    <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
    </styleSheet>
    """
}
