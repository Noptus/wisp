import AppKit
import WebKit

/// An opt-in, in-memory site for the isolated browser benchmark. Only requests
/// for this scheme enter the fixture. The reverse mapping never loads a URL.
@MainActor final class BrowserFixture: NSObject, WKURLSchemeHandler {
  private static let scheme = "wisp-test"
  private enum Site: String {
    case youtube, google, github, wikipedia, reader

    var name: String {
      switch self {
      case .youtube: return "YouTube"
      case .google: return "Google"
      case .github: return "GitHub"
      case .wikipedia: return "Wikipedia"
      case .reader: return "Field Notes"
      }
    }
  }

  private struct Page {
    let site: Site
    var query = ""
    var video: Int?
    var article: Int?
  }

  static func local(_ https: URL) throws -> URL {
    guard parse(https, scheme: "https") != nil,
      var parts = URLComponents(url: https, resolvingAgainstBaseURL: false)
    else { throw URLError(.unsupportedURL) }
    parts.scheme = scheme
    guard let result = parts.url else { throw URLError(.badURL) }
    return result
  }

  static func web(_ local: URL) -> URL? {
    guard let page = parse(local, scheme: scheme), page.site != .reader,
      var parts = URLComponents(url: local, resolvingAgainstBaseURL: false)
    else { return nil }
    parts.scheme = "https"
    return parts.url
  }

  private static func parse(_ url: URL, scheme: String) -> Page? {
    guard url.baseURL == nil, url.absoluteString.utf8.count <= 2048,
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.scheme == scheme, let host = parts.percentEncodedHost,
      parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil
    else { return nil }
    let path = parts.percentEncodedPath
    if host == "reader", scheme == Self.scheme, parts.percentEncodedQuery == nil,
      let n = (1...3).first(where: { path == "/page/\($0)" })
    {
      return Page(site: .reader, article: n)
    }
    let site: Site
    let route: (path: String, key: String)
    switch host {
    case "www.youtube.com", "youtube.com":
      site = .youtube
      route = ("/results", "search_query")
    case "www.google.com", "google.com":
      site = .google
      route = ("/search", "q")
    case "www.github.com", "github.com":
      site = .github
      route = ("/search", "q")
    case "www.wikipedia.org", "en.wikipedia.org", "wikipedia.org":
      site = .wikipedia
      route = ("/wiki/Special:Search", "search")
    default: return nil
    }
    if path == "/" || path.isEmpty {
      return parts.percentEncodedQuery == nil ? Page(site: site) : nil
    }
    guard let items = parts.queryItems, items.count == 1, let value = items.first?.value,
      !value.isEmpty, value.count <= 120, value.rangeOfCharacter(from: .controlCharacters) == nil
    else { return nil }
    if site == .youtube, path == "/watch", items[0].name == "v",
      let index = videos.indices.first(where: { videoID($0) == value })
    {
      return Page(site: site, video: index)
    }
    guard path == route.path, items[0].name == route.key else { return nil }
    return Page(site: site, query: value)
  }

  func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
    guard let url = task.request.url, let page = Self.parse(url, scheme: Self.scheme),
      task.request.httpMethod == "GET"
    else {
      task.didFailWithError(URLError(.unsupportedURL))
      return
    }
    let bytes = Data(Self.html(page).utf8)
    task.didReceive(
      URLResponse(
        url: url, mimeType: "text/html",
        expectedContentLength: bytes.count, textEncodingName: "utf-8"))
    task.didReceive(bytes)
    task.didFinish()
  }

  func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
    // All responses finish synchronously on the main actor.
  }

  private static func escape(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "'", with: "&#39;")
  }

  private static let videos = [
    "Harbor lights at dawn", "Inside a letterpress studio", "The night sky in winter",
    "Paths along the estuary", "A page from the workshop", "A view beyond the moon",
  ]
  private static func videoID(_ index: Int) -> String { "wispVideo0\(index + 1)" }

  private static func cards(_ site: Site) -> String {
    videos.indices.map { i in
      let movie = site == .youtube
      let link =
        movie
        ? "wisp-test://www.youtube.com/watch?v=\(videoID(i))"
        : "wisp-test://reader/page/\(i % 3 + 1)"
      let title = videos[i]
      return """
        <a class="\(movie ? "video" : "result")" data-ordinal="\(i+1)" href="\(link)" aria-label="\(title)">
          <span class="index" aria-hidden="true">0\(i+1)</span><strong>\(title)</strong>
          <span class="kind" aria-hidden="true">\(movie ? "Video" : "Article")  ›</span>
        </a>
        """
    }.joined()
  }

  private static func navigation(_ current: Int?) -> String {
    let links = (1...3).map { n in
      let mark = n == current ? " aria-current=\"page\"" : ""
      return "<a href=\"wisp-test://reader/page/\(n)\"\(mark)>Page \(n)</a>"
    }.joined()
    return "<nav aria-label=\"Field Notes pages\">\(links)</nav>"
  }

  private static func html(_ page: Page) -> String {
    let q = escape(page.query)
    let name = page.site.name
    let number = page.article ?? 0
    let topic = page.video.map { videos[$0] } ?? (q.isEmpty ? name : q)
    let id = page.video.map(videoID) ?? ""
    let headline: String
    let feature: String
    if let n = page.article {
      headline = articles[n - 1].title
      feature = navigation(n)
    } else if let i = page.video {
      headline = videos[i]
      feature = "<div class=\"player\" aria-label=\"Local video placeholder\">▶</div>"
    } else {
      headline = q.isEmpty ? "Explore \(name)" : "\(name) results for “\(q)”"
      feature = "<section aria-label=\"Results\" class=\"cards\">\(cards(page.site))</section>"
    }
    let article = articles[(page.article.map { $0 - 1 } ?? page.video ?? 0) % articles.count]
    let chapters = article.chapters.enumerated().map { index, chapter in
      """
      <section class="chapter">
        <div class="art" style="--tone:\((index * 23 + article.hue) % 360)" aria-hidden="true"></div>
        <div class="eyebrow">Field Notes  /  \(article.title)  /  0\(index + 1)</div>
        <h2>\(chapter.0)</h2><p>\(chapter.1)</p>
      </section>
      """
    }.joined()
    return """
      <!doctype html>
      <html lang="en"><head><meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'none'; connect-src 'none'; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'; object-src 'none'">
      <meta name="viewport" content="width=device-width,initial-scale=1">
      <title>\(headline) · LOCAL TEST</title><style>\(css)</style></head>
      <body data-site="\(page.site.rawValue)" data-query="\(q)" data-page="\(number)" data-video="\(id)">
      <header>
        <div class="bar"><span class="badge">LOCAL TEST</span><strong>\(name)</strong>
          <input id="search" type="search" aria-label="Search" placeholder="Search" value="\(q)"
            autocomplete="off" spellcheck="false">
          <button type="button" popovertarget="library">Library</button>
          <button type="button" popovertarget="guide">Guide</button>
          <button type="button" popovertarget="about">About</button>
        </div>
        <h1 title="\(topic)">\(headline)</h1>
      </header>
      <main>
        \(feature)
        <article aria-label="\(article.title)">\(chapters)</article>
        \(navigation(page.article))
      </main>
      <aside popover id="library"><h2>Field Notes</h2>\(navigation(page.article))</aside>
      <aside popover id="guide"><h2>Try a command</h2><p>Say “Show links” and choose a number.</p></aside>
      <aside popover id="about"><h2>Local browser test</h2><p>These sample pages run on this Mac. Searches stay here.</p></aside>
      </body></html>
      """
  }

  private static let css = """
    :root{color-scheme:light dark;--bg:#f4f6fb;--paper:#fff;--line:#dce1ea;--ink:#17223c;
      --dim:#596682;--accent:#254dbe;--wash:#eaf0ff;font:15px -apple-system,BlinkMacSystemFont,sans-serif}
    @media(prefers-color-scheme:dark){:root{--bg:#16181f;--paper:#222632;--line:#393f51;
      --ink:#f6f7ff;--dim:#b6bfd5;--accent:#adc5ff;--wash:#283960}}
    *{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink)}
    header{background:var(--paper);border-bottom:1px solid var(--line)}
    .bar,main,h1{width:min(900px,94%);margin:auto}
    main{padding-top:12px}
    .bar,nav,.cards a{display:flex;align-items:center;gap:10px}
    .bar{min-height:60px;padding:10px 0;flex-wrap:wrap}
    .badge,.eyebrow,.index{font-size:11px;letter-spacing:1px;color:var(--accent);font-weight:700}
    .badge,.index{background:var(--wash);padding:6px 9px;border-radius:8px}
    input,button,nav a{font:inherit;color:inherit;padding:7px 12px;border:1px solid var(--line);
      background:var(--bg);border-radius:9px}input{flex:1;min-width:100px;width:160px}
    button,nav a{cursor:pointer;font-size:14px;font-weight:550}
    :focus-visible{outline:3px solid var(--accent);outline-offset:2px}
    h1{font-size:clamp(20px,3vw,27px);letter-spacing:-.7px;line-height:36px;margin:4px auto 15px;
      overflow:hidden;white-space:nowrap;text-overflow:ellipsis}
    a{color:inherit;text-decoration:none}nav{margin:16px 0 42px}
    .cards{display:grid;gap:7px}
    .cards a{background:var(--paper);padding:8px 15px;border-radius:13px;border:1px solid var(--line);
      min-height:50px;box-shadow:0 2px 6px #18254e06}
    .kind{margin-left:auto;color:var(--dim);font-size:13px;white-space:nowrap}
    a:hover,button:hover,[aria-current=page]{background:var(--wash);color:var(--accent);border-color:var(--accent)}
    .player{display:grid;place-items:center;min-height:240px;background:#1a2138;color:white;border-radius:20px;font-size:42px}
    article{max-width:680px;margin:32px auto}
    .chapter{display:grid;grid-template-rows:minmax(155px,1fr) auto auto auto;min-height:calc(530px + 12.5vh);
      padding:24px 0 36px;border-top:1px solid var(--line)}
    .art{border-radius:18px;margin-bottom:26px;
      background:radial-gradient(circle at 73% 37%,#fff9cd 0 8%,transparent 8.3%),
      linear-gradient(160deg,transparent 58%,hsl(var(--tone) 41% 32%) 58.2%),
      linear-gradient(23deg,hsl(var(--tone) 34% 48%) 37%,transparent 37.2%),
      linear-gradient(hsl(var(--tone) 58% 76%),#fff1c8)}
    .chapter:nth-child(even) .art{transform:scaleX(-1)}
    h2{font-size:27px;letter-spacing:-.65px;margin:9px 0 4px}
    p{font:20px/1.6 Georgia,serif;margin:8px 0 0}
    aside{border:1px solid var(--line);border-radius:20px;color:var(--ink);background:var(--paper);
      padding:24px;max-width:400px;box-shadow:0 22px 65px #0003}
    @media(max-width:620px){.bar{gap:6px}input{order:5;flex-basis:100%}.kind{display:none}
      .cards a{padding:7px 9px;min-height:44px}.bar button{font-size:12px;padding:6px}}
    """

  /// Eight illustrated sections per article ensure there is at least 4,000 px
  /// of scroll travel, even on a large display.
  private struct Article {
    let title: String
    let hue: Int
    let chapters: [(String, String)]
  }
  private static let articles: [Article] = [
    Article(
      title: "The first ferry", hue: 188,
      chapters: [
        (
          "The quay before sunrise",
          """
          Before the town clock strikes six, three people are already waiting beside the water. A baker wears a white apron under a long coat. A student wheels a bicycle past a stack of rope. The third passenger carries nothing but a folded paper bag, still warm enough to let out a thin curl of steam.
          """
        ),
        (
          "A line in the water",
          """
          From this side of the channel the incoming boat looks stationary. Only a narrow wrinkle behind the stern gives away its progress. The wrinkle grows until it reaches the pilings and lifts a row of sleeping gulls. They shake their heads in sequence as the wave travels along the wall.
          """
        ),
        (
          "The gate",
          """
          One deckhand opens a gate just wide enough to let the bicycles through first. Each rider knows where to stand. The most experienced lean their front wheels into a corner, leaving a clear path for a mother with a small child and two enormous bags of groceries.
          """
        ),
        (
          "Crossing the current",
          """
          A passenger points out how the bow faces the old warehouse while the ferry moves towards a landing several buildings downstream. The current is carrying us sideways. Near the opposite bank, the pilot eases the wheel around and the bow begins to follow the direction of travel.
          """
        ),
        (
          "An unexpected quiet",
          """
          Halfway across, the sound of the road falls away. A bicycle bell rattles very softly against its bracket. Above us the deck is quiet enough to hear the wind dragging a loose edge of canvas across a rail. Nobody takes a telephone out for the view.
          """
        ),
        (
          "Windows on the hillside",
          """
          A line of windows turns gold as the sun reaches the hill beyond the harbor. Each building briefly appears to have its own lamp. The effect lasts for less than a minute. By the time the ferry reaches the breakwater, the reflections have faded into the morning sky.
          """
        ),
        (
          "The other shore",
          """
          On the far bank a crew member catches a line and slides it over a short iron post. The ramp begins to lower. A pair of narrow yellow marks on the wood meet their matching marks on the landing, a familiar signal to the passengers waiting at the gate.
          """
        ),
        (
          "The return ticket",
          """
          The baker disappears into a side street and the cyclist turns towards the school. On the bench by the water, I turn my return ticket over. Someone has drawn a small map of the harbor on the back, complete with the old warehouse and a hand drawn arrow pointing home.
          """
        ),
      ]),
    Article(
      title: "An afternoon in ink", hue: 25,
      chapters: [
        (
          "A room above the market",
          """
          A narrow stairway at the back of the market leads to a print shop. The windows are open and the fruit sellers can be heard calling out their prices below. On the table nearest the door, a long row of letters waits to become the heading of a new neighborhood newspaper.
          """
        ),
        (
          "Reading backwards",
          """
          The letters on the ends of the metal blocks face the wrong way. My guide picks up a capital R and holds it against a small mirror. A nick along one edge gives her fingers a reference point, so she seldom has to stop and check the orientation of a letter.
          """
        ),
        (
          "The measure of a line",
          """
          The printer assembles one line at a time in a metal tray that fits in her palm. When the last word falls just short of the end, she changes the spaces between words. Three tiny adjustments bring the last letter into alignment without disturbing the rhythm of the sentence.
          """
        ),
        (
          "A test in blue",
          """
          On a glass slab a dab of deep blue ink gradually becomes a broad translucent rectangle. A hand roller passes over it again and again. Each pass makes a slightly different sound. When the roller begins to whisper evenly from one side to the other, the printer sets it down.
          """
        ),
        (
          "First impressions",
          """
          The first sheet comes away from the press with a pale corner and an unexpectedly bold comma. We carry it to the window. Under the stronger light we can see a small thread caught beside the comma and a faint crease running right across the pale part of the sheet.
          """
        ),
        (
          "A correction in the margin",
          """
          A reader from the market arrives to check the list of stallholders. She spots a missing letter in a family name. The printer loosens the frame, lifts a few blocks with tweezers and adds the missing piece. The reader watches the second proof emerge and breaks into a smile.
          """
        ),
        (
          "The drying rack",
          """
          Every shelf of the drying rack holds a single sheet. Seen from the doorway, the edges form a ladder of white lines against the dark wall. The top shelf has already filled. We pass the final sheets down to a child who has volunteered to look after the bottom row.
          """
        ),
        (
          "Closing the cases",
          """
          By evening the market below is quiet. Returning the letters to their compartments takes almost as much concentration as assembling the first lines. The printer finds a stray full stop on the floor, wipes it with a cloth and drops it into the very last drawer before closing the shop.
          """
        ),
      ]),
    Article(
      title: "A night on the ridge", hue: 238,
      chapters: [
        (
          "The last bend",
          """
          The observatory comes into view just beyond a stand of pines. Its round roof is still the color of the afternoon sky. At the gate our guide hands each of us a notebook, a soft pencil and a folded chart of the stars that will rise over the ridge tonight.
          """
        ),
        (
          "Waiting for darkness",
          """
          Inside the dome we sit on a wooden bench and listen to a description of the landscape. At first I can see little more than the pale edge of the doorway. Slowly a ladder, a narrow table and the legs of a tall instrument begin to separate from the shadows.
          """
        ),
        (
          "A moving roof",
          """
          The guide turns a wheel and the opening in the roof travels around the room. A thin strip of blue sky follows it. When the opening reaches the east, the first bright point of the evening appears just above the trees, almost exactly where the chart places it.
          """
        ),
        (
          "Finding a familiar shape",
          """
          Our notebooks begin with a sketch of a crooked line of stars. The guide invites us to add the dimmer points we can see between the bright ones. We compare drawings under a small red lamp. Two people have drawn the same tiny triangle near the end of the line.
          """
        ),
        (
          "At the eyepiece",
          """
          Through the telescope, what looked like one point of light separates into two. One looks warm and the other almost white. I move my eye a little too far to the side and both disappear. A small adjustment brings them back into the center of the circular view.
          """
        ),
        (
          "An interval of cloud",
          """
          A bank of cloud hides the eastern sky. We use the interval to compare our charts with a large paper map pinned to the wall. The paper has softened at every fold. Along the lower edge, several generations of visitors have penciled the dates of particularly clear nights.
          """
        ),
        (
          "The ridge after midnight",
          """
          Outside, the path is just visible in the light from the sky. A soft rustling comes from the trees below the dome. The guide points to a gap in the clouds, and within a few minutes the crooked line we drew earlier reappears much higher above the horizon.
          """
        ),
        (
          "A note for tomorrow",
          """
          Before leaving I draw the outline of the ridge across the bottom of the last page. It gives the stars a place in the landscape I know. At home the next evening, I take the notebook into the garden and find the small triangle again between two neighboring rooftops.
          """
        ),
      ]),
  ]
}
