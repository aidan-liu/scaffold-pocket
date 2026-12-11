/*
 * Copyright 2026 Async-IO.org
 * Modified 2026 by Scaffold LLC for Scaffold Pocket.
 *
 * Licensed under the Apache License, Version 2.0 (the "License"); you may not
 * use this file except in compliance with the License. You may obtain a copy of
 * the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS, WITHOUT
 * WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the
 * License for the specific language governing permissions and limitations under
 * the License.
 */
// ABOUTME: The look of the authorization pages: the github.com/aidan-liu/scaffold-pocket tokens as a sign-in card with notices,
// ABOUTME: inline in each page and allowed by its CSP hash, and Scaffold's mark as inline SVG markup.

/// The stylesheet and the logo of the authorization pages.
///
/// | Token | Value | Use |
/// |---|---|---|
/// | `--font-body`, `--font-mono` | system stacks | no web font |
/// | `--color-bg` | `#1c1c1b` | the card; the `html` gradient `#121211` > `#1c1c1b` > `#242423` |
/// | `--color-text` | `#f4f3f0` | body text and headings |
/// | `--color-muted` | `#a8a7a2` | secondary text and the footer |
/// | `--color-border` | `#3a3a37` | the card, panels, fields |
/// | `--color-code-bg` | `#171716` | code, panels, fields |
/// | `--color-accent` | `#7cb4ff` | links, the focus ring, an information notice |
/// | `--color-brand` | `#f4f3f0` | the primary button, a success notice; hover `#ffffff`, text `#121211` |
/// | `--color-error` | `#ff8a7a` | an error notice |
/// | `--color-warning` | `#fbbf24` | a warning notice |
///
/// Layout: the logo and wordmark above a centred card 440 px wide, the footer below; an
/// 8 px spacing scale; every control at least 44 px tall. One dark theme, no
/// `prefers-color-scheme` rule. It names no URL: the pages' CSP (`default-src 'none'`)
/// loads nothing.
enum OAuthPageStyle {

    /// The pages' whole stylesheet. Its SHA-256 is the CSP's one `style-src`.
    static let stylesheet = """
        :root{--font-body:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Oxygen,Ubuntu,Cantarell,\
        "Fira Sans","Droid Sans","Helvetica Neue",sans-serif;\
        --font-mono:"SF Mono",SFMono-Regular,ui-monospace,"DejaVu Sans Mono",Menlo,Consolas,monospace;\
        --color-bg:#1c1c1b;--color-text:#f4f3f0;--color-muted:#a8a7a2;--color-border:#3a3a37;\
        --color-code-bg:#171716;--color-accent:#7cb4ff;--color-brand:#f4f3f0;--color-brand-hover:#ffffff;\
        --color-on-brand:#121211;--color-error:#ff8a7a;--color-warning:#fbbf24;\
        --space-1:8px;--space-2:16px;--space-3:24px;--space-4:32px;--space-6:48px;--control:44px}\
        *,*::before,*::after{box-sizing:border-box}\
        html{color-scheme:dark;min-height:100%;font-family:var(--font-body);color:var(--color-text);\
        background:#242423 linear-gradient(180deg,#121211 0%,#1c1c1b 40%,#242423 100%) no-repeat;\
        line-height:1.5;-webkit-font-smoothing:antialiased}\
        body{margin:0}\
        .shell{display:flex;flex-direction:column;gap:var(--space-3);width:100%;\
        max-width:calc(440px + 2 * var(--space-2));min-height:100vh;margin:0 auto;\
        padding:var(--space-6) var(--space-2) var(--space-4)}\
        .brand{display:flex;align-items:center;justify-content:center;gap:var(--space-1)}\
        .logo{display:block;flex:none}\
        .wordmark{font-size:1.375rem;font-weight:700;letter-spacing:-0.02em}\
        .card{padding:var(--space-4);background:var(--color-bg);border:1px solid var(--color-border);\
        border-radius:12px;box-shadow:0 8px 24px rgba(0,0,0,.35);overflow-wrap:anywhere}\
        .card>:last-child{margin-bottom:0}\
        .site-footer{margin-top:auto;text-align:center;font-size:.8125rem;color:var(--color-muted)}\
        .site-footer a{display:inline-flex;align-items:center;min-height:var(--control);padding:0 4px;\
        color:var(--color-muted);text-decoration:none}\
        .site-footer a:hover{color:var(--color-text);text-decoration:underline}\
        h1{margin:0 0 var(--space-2);font-size:1.5rem;font-weight:600;letter-spacing:-0.01em;line-height:1.25}\
        p{margin:0 0 var(--space-2)}\
        a{color:var(--color-accent);text-underline-offset:.15em}\
        :focus-visible{outline:2px solid var(--color-accent);outline-offset:2px}\
        code{font-family:var(--font-mono);font-size:.875em;background:var(--color-code-bg);\
        padding:2px 6px;border-radius:4px;overflow-wrap:anywhere}\
        .hint{color:var(--color-muted);font-size:.875rem}\
        dl{display:grid;grid-template-columns:max-content minmax(0,1fr);gap:var(--space-1) var(--space-2);\
        margin:0 0 var(--space-3);padding:var(--space-2);border:1px solid var(--color-border);border-radius:8px;\
        background:var(--color-code-bg);font-size:.9375rem}\
        dt{color:var(--color-muted)}dd{margin:0;min-width:0;overflow-wrap:anywhere}\
        .notice{padding:12px var(--space-2);border:1px solid var(--color-border);\
        border-left:4px solid var(--color-accent);border-radius:8px;background:var(--color-code-bg);\
        color:var(--color-text);font-size:.9375rem}\
        .notice.info{background:#1f2228}\
        .notice.success{border-left-color:var(--color-brand);background:#1c2617}\
        .notice.warning{border-left-color:var(--color-warning);background:#2f2410}\
        .notice.error{border-left-color:var(--color-error);background:#33190f}\
        form{margin:0 0 var(--space-2)}\
        label{display:block;margin-bottom:var(--space-1);font-size:.875rem;font-weight:500;color:var(--color-muted)}\
        input{display:block;width:100%;min-height:var(--control);margin-bottom:var(--space-2);padding:10px 12px;\
        border:1px solid var(--color-border);border-radius:6px;background:var(--color-code-bg);\
        color:var(--color-text);font-family:var(--font-mono);font-size:1rem;transition:border-color .15s}\
        input:focus{border-color:var(--color-accent)}\
        button{display:block;width:100%;min-height:var(--control);padding:10px var(--space-3);\
        border:1px solid transparent;border-radius:6px;background:var(--color-brand);color:var(--color-on-brand);\
        font-family:var(--font-body);font-size:1rem;font-weight:600;cursor:pointer;transition:background .15s}\
        button:hover{background:var(--color-brand-hover)}\
        @media (max-width:480px){.shell{padding:var(--space-4) var(--space-2) var(--space-3)}\
        .card{padding:var(--space-3) var(--space-2)}\
        dl{grid-template-columns:minmax(0,1fr);gap:0}dd{margin-bottom:var(--space-1)}}
        """

    /// Scaffold's mark, as inline SVG markup: the CSP loads no image, and inline markup
    /// fetches nothing. It carries presentation attributes only, which `style-src` does
    /// not govern. The faces are paper; the stroke is the page's top colour, so the three
    /// faces read apart.
    static let logo = """
        <svg class="logo" viewBox="7 6 26 28" width="37" height="40" fill="none" aria-hidden="true" \
        focusable="false"><g fill="#f4f3f0" stroke="#121211" stroke-width="2.2" stroke-linecap="round" \
        stroke-linejoin="round"><path d="M18.55 9.05Q20 8.2 21.45 9.05L28.75 13.25Q30.2 14.1 28.75 14.95L21.45 19.15Q20 20 18.55 19.15L11.25 14.95Q9.8 14.1 11.25 13.25L18.55 9.05Z"/>\
        <path d="M11.25 14.95L18.55 19.15Q20 20 20 21.65V30.15Q20 31.8 18.55 30.95L11.25 26.75Q9.8 25.9 9.8 24.25V15.75Q9.8 14.1 11.25 14.95Z"/>\
        <path d="M21.45 19.15L28.75 14.95Q30.2 14.1 30.2 15.75V24.25Q30.2 25.9 28.75 26.75L21.45 30.95Q20 31.8 20 30.15V21.65Q20 20 21.45 19.15Z"/></g></svg>
        """
}
