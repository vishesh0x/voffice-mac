import VofficeCore

/// The words for what a save over a file can lose (the ids come from the core's save check, rust/core/src/save_loss.rs).
/// The names match the Android app (app/src/main/res/values/strings.xml, loss_*).
public enum SaveLossText {
    /// The name of one kind of content ("Pivot tables"); an id that is not known shows as it is.
    public static func name(_ id: String) -> String {
        switch id {
        case "macros": return "Macros"
        case "custom_xml": return "Custom XML data"
        case "custom_properties", "document_properties": return "Document properties"
        case "embedded_objects": return "Embedded objects"
        case "smartart": return "SmartArt graphics"
        case "charts": return "Charts that Voffice cannot show"
        case "form_controls", "forms": return "Form controls"
        case "digital_signatures": return "Digital signatures"
        case "pivot_tables": return "Pivot tables"
        case "excel_tables": return "Excel tables"
        case "threaded_comments": return "Comment replies"
        case "external_links": return "Links to other workbooks"
        case "slicers": return "Slicers and timelines"
        case "data_connections": return "Data connections and queries"
        case "print_setup": return "Print settings"
        case "shapes", "text_boxes": return "Shapes and text boxes"
        case "glossary": return "Building blocks"
        case "equations": return "Equations (they stay as text)"
        case "content_controls": return "Content controls"
        case "fields": return "Fields"
        case "headers_footers": return "Headers and footers for first or even pages"
        case "database_ranges": return "Database ranges"
        case "sections": return "Sections"
        case "indexes": return "Indexes and bibliographies"
        default: return id.replacingOccurrences(of: "_", with: " ")
        }
    }

    /// One line of the list: the name, with the number of items lost when the file had more than one.
    public static func line(_ loss: SaveLoss) -> String {
        let lost = loss.before >= loss.after ? loss.before - loss.after : 0
        return loss.before > 1 ? "\(name(loss.id)) (\(lost))" : name(loss.id)
    }

    /// The list for the save sheet (guide section 8.6): at most `limit` lines, then "and 3 more".
    public static func list(_ losses: [SaveLoss], limit: Int = 5) -> [String] {
        // Two ids can have the same name ("shapes" and "text_boxes"): show each name once.
        var seen = Set<String>()
        var lines: [String] = []
        for loss in losses {
            let n = name(loss.id)
            if seen.insert(n).inserted { lines.append(line(loss)) }
        }
        guard lines.count > limit else { return lines }
        let rest = lines.count - limit
        return Array(lines.prefix(limit)) + ["and \(rest) more"]
    }
}
