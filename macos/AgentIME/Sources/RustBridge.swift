import Foundation

struct TemplateCandidate: Decodable {
    let templateId: String
    let title: String
    let trigger: String
    let preview: String
    let score: Int64

    enum CodingKeys: String, CodingKey {
        case templateId = "template_id"
        case title
        case trigger
        case preview
        case score
    }
}

final class RustBridge {
    private var selectedTitle: String?

    static func defaultBridge() -> RustBridge {
        RustBridge()
    }

    func candidates(for input: String) -> [TemplateCandidate] {
        // This placeholder keeps the InputMethodKit host shape reviewable while
        // the generated C header/link step is added in the next slice.
        if "review".hasPrefix(input.lowercased()) || input.lowercased() == "rev" {
            return [
                TemplateCandidate(
                    templateId: "review",
                    title: "Review",
                    trigger: "review",
                    preview: "Run a quiet parallel review.",
                    score: 394
                )
            ]
        }

        return []
    }

    func selectCandidate(title: String) {
        selectedTitle = title
    }

    func expand(templateId: String) -> String? {
        if templateId == "review" {
            return "Run a quiet parallel review.\nSubmit the result according to the configured rule."
        }

        return nil
    }
}

