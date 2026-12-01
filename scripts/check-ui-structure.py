#!/usr/bin/env python3
"""Static guard for VieZip's window structure.

Each rule encodes a UI defect that already reached the user once (builds 18-22):
toolbar re-laid out on every tab switch, duplicate collapse buttons, actions pushed
to the wrong edge, a blurred first row, a duplicate Settings menu item, duplicate
menu commands. Build 27 adds the layout conventions of the UI review (D/C rules):
one token file for fixed sizes, one context menu for every view mode, the same
double-click and sort order in List, Columns and Gallery. Run directly or through scripts/check.sh; exit status 1 on any violation.
It checks structure only; it does not replace looking at the running app.
"""
import pathlib
import re
import sys

BASE = pathlib.Path(__file__).resolve().parents[1]
SRC = BASE / 'VieZip'
results = []


def read(name):
    return (SRC / name).read_text(encoding='utf-8')


def block(text, header):
    """Body of the first `{ ... }` after `header` (brace matched, strings ignored roughly)."""
    start = text.find(header)
    if start < 0:
        return None
    i = text.index('{', start)
    depth = 0
    for j in range(i, len(text)):
        if text[j] == '{':
            depth += 1
        elif text[j] == '}':
            depth -= 1
            if depth == 0:
                return text[i:j + 1]
    return None


def check(rule, ok, detail=''):
    results.append((rule, ok, detail))


def code_only(text):
    """Drop // comments so rules match code, not the explanations that cite old mistakes."""
    return '\n'.join(re.sub(r'//.*$', '', line) for line in text.splitlines())


content = code_only(read('ContentView.swift'))
settings = code_only(read('SettingsView.swift'))
app = code_only(read('VieZipApp.swift'))
ui_files = {name: code_only(read(name)) for name in
            ['ContentView.swift', 'SettingsView.swift', 'ColumnBrowserView.swift', 'GalleryView.swift',
             'BrowserPanels.swift', 'PreviewPane.swift', 'CaseworkSheets.swift', 'VieZipApp.swift']}

shell = block(content, 'private struct BrowserShell')
tab_view = block(content, 'private struct ArchiveBrowserView')
check('W1 window shell (BrowserShell) exists', shell is not None and tab_view is not None)

chrome = [r'\.toolbar\s*\{', r'\.searchable\(', r'\.inspector\(', r'NavigationSplitView\(']
if shell and tab_view:
    outside = content.replace(shell, '')
    for pattern in chrome:
        check(f'W2 {pattern} only in the window shell (not rebuilt per tab)',
              re.search(pattern, shell) is not None and re.search(pattern, outside) is None)
    for pattern in chrome:
        check(f'W3 per-tab view has no {pattern}', re.search(pattern, tab_view) is None)

root = block(content, 'struct ContentView: View')
root_body = block(root or '', 'var body: some View') if root else None
check('W5 split view is the window root (nothing stacked above it; otherwise the first row is blurred)',
      root_body is not None and 'BrowserShell(' in root_body and 'VStack' not in root_body and 'TabStrip(' not in root_body)
check('W6 tab strip is a top safe-area bar of the content column, outside the per-tab identity',
      shell is not None and re.search(r'\.safeAreaBar\(edge: \.top[^{]*\{\s*if workspace\.isTabBarVisible \{\s*TabStrip\(', shell) is not None)
check('W7 floating bars use safeAreaBar, not safeAreaInset (the system then blurs only what scrolls under them)',
      all('.safeAreaInset(' not in text for text in ui_files.values()))

ids = re.findall(r'^.*\.id\(tab\.id\).*$', content, flags=re.M)
check('W4 .id(tab.id) only on per-tab content (browser view, sidebar tree)',
      all(('ArchiveBrowserView' in line or 'ArchiveSidebar' in line or line.strip() == '.id(tab.id)') for line in ids),
      '; '.join(line.strip() for line in ids))

for name, text in ui_files.items():
    check(f'T1 no .primaryAction placement in {name} (macOS puts it at the leading edge)',
          '.primaryAction' not in text)
    check(f'T2 no scroll edge effect override in {name} (the system draws it under real bars)',
          'scrollEdgeEffectStyle(' not in text)
    check(f'F1 every .focusable() in {name} turns off the extra focus ring',
          text.count('.focusable()') == text.count('.focusEffectDisabled()'))

check('T3 main window has no custom sidebar toggle (one system toggle only)',
      'sidebar.left' not in (shell or '') and '.toolbar(removing: .sidebarToggle)' not in content)
check('T4 single preview toggle in the toolbar',
      len(re.findall(r'systemImage:\s*"sidebar\.right"', content)) == 1)
check('T5 collapse buttons are plain buttons, not Toggles (no permanent "pressed" blue)',
      shell is not None and re.search(r'Toggle\(isOn:\s*\$workspace\.(showPreview|showSidebar)', shell) is None)

actions = block(shell or '', 'private var actionItems')
prominent = re.search(r'ToolbarItem\([^)]*\)\s*\{(?:(?!ToolbarItem\().)*?\.buttonStyle\(\.glassProminent\)(?:(?!ToolbarItem\().)*?\}\s*'
                      r'(?:\s*//[^\n]*\n)*\s*\.sharedBackgroundVisibility\(\.hidden\)', content, flags=re.S)
check('T6 the prominent Extract item has its own glass (no shared background: the blue spread to the preview toggle in build 29)',
      actions is not None and '.glassProminent' in actions and prominent is not None)

sidebar = block(settings, 'private var sidebar')
check('S1 Settings sidebar always visible (constant .all)', 'NavigationSplitView(columnVisibility:.constant(.all))' in settings)
check('S2 Settings removes the collapse button on the sidebar column itself',
      sidebar is not None and '.toolbar(removing:.sidebarToggle)' in sidebar)
check('S3 Settings sidebar has a fixed width', sidebar is not None and re.search(r'navigationSplitViewColumnWidth\(\d+\)', sidebar) is not None)

check('M1 no app-defined Settings item (the Settings scene already adds one)',
      re.search(r'CommandGroup\(replacing:\s*\.appSettings\)', app) is None)
present = block(app, 'func presentBrowser()')
check('W8 an open window is only brought forward, never re-presented with openWindow (window flashed white on each open in build 29)',
      present is not None and app.count('showBrowser?()') == 1 and 'showBrowser?()' in present
      and 'isVisible' in present)

commands = block(app, 'var body:some Commands')
titles = re.findall(r'(?<![A-Za-z])(?:Button|Toggle)\("([^"]+)"', commands or '')
toggles = re.findall(r'viewModeToggle\("([^"]+)"', commands or '')
names = titles + toggles
dupes = sorted({t for t in names if names.count(t) > 1})
check('M2 every menu command appears once', commands is not None and not dupes, ', '.join(dupes))

# D: fixed fonts and the main sizes live in DesignTokens.swift only (no drifting literals).
all_swift = {p.name: code_only(p.read_text(encoding='utf-8')) for p in SRC.glob('*.swift')}
literal_fonts = sorted(name for name, text in all_swift.items()
                       if name != 'DesignTokens.swift' and re.search(r'\.system\(size:', text))
check('D1 no .system(size:) outside DesignTokens.swift', not literal_fonts, ', '.join(literal_fonts))
check('D2 list/column row heights come from UI.Row',
      all(re.search(r'defaultMinListRowHeight\s*,\s*(compactRows|\d)', t) is None for t in ui_files.values()))
check('D3 tab strip height comes from UI.Tabs', re.search(r'\.frame\(height:\s*\d+\)\s*\n\s*\.animation', content) is None
      and 'UI.Tabs.rowHeight' in content)
check('D4 sheets use the shared form/quick-look sizes',
      all(re.search(r'\.frame\(width:\s*(460|580|600|720)\b', t) is None for t in ui_files.values()))

# C: one context menu and one double-click path for List, Columns and Gallery.
columns = ui_files['ColumnBrowserView.swift']
gallery = ui_files['GalleryView.swift']
check('C1 List and Columns use EntryContextMenu', columns.count('EntryContextMenu(') >= 2)
check('C2 Gallery uses EntryContextMenu', 'EntryContextMenu(' in gallery)
check('C3 Columns open on the system primary action, not a per-row double-tap gesture',
      'TapGesture(count' not in columns and columns.count('primaryAction:') >= 2)
check('C4 Gallery follows the table sort order', 'displayedEntries(sortedBy:' in gallery)
check('C5 bottom bar has no permanent read-only label (it lives in the format badge help)',
      re.search(r'Label\("Chỉ đọc"', content) is None)
check('C6 opening overlay offers Cancel', 'cancelOpening(' in content)

# R: sidebar and preview columns stay user-resizable (build 31). Writing the measured width
# must not rebuild the window, and the ideal width must follow the last drag, otherwise the
# system re-applies the old ideal and the divider snaps back while dragging.
workspace = code_only(read('Workspace.swift'))
check('R1 column widths are not observed (drag does not rebuild the window)',
      re.search(r'@ObservationIgnored\s+var\s+sidebarWidth', workspace) is not None
      and re.search(r'@ObservationIgnored\s+var\s+previewWidth', workspace) is not None)
check('R2 column ideal widths follow the last drag, not a value frozen at init',
      shell is not None and 'inspectorColumnWidth(min:' in shell and 'navigationSplitViewColumnWidth(min:' in shell
      and re.search(r'@State\s+private\s+var\s+(sidebarIdeal|inspectorIdeal)', shell) is None)
check('R3 width is measured before the column-width modifier (outside it pins the column)',
      shell is not None
      and re.search(r'ColumnWidth\([^)]*\)\s*\.onGeometryChange', shell) is None
      and len(re.findall(r'\.onGeometryChange[\s\S]{0,200}?\}\s*\}\s*\.(navigationSplitViewColumnWidth|inspectorColumnWidth)\(', shell)) == 2)

# H: start screen (ViePDF-style layout, 01/12/2026, build 33).
start = block(content, 'private struct StartScreen')
check('H1 start screen exists and the welcome view uses it', start is not None and 'StartScreen(workspace:' in content)
check('H2 start screen scrolls and lays out "Tiếp tục duyệt" cards in an even, non-lazy grid',
      start is not None and 'ScrollView' in start and 'cardGrid' in start and 'LazyVGrid' not in start
      and 'UI.Start.cardMinWidth' in start)
check('H3 dragging files over the window highlights the drop zone (onDrop isTargeted is bound)',
      re.search(r'onDrop\(of:\s*\[\.fileURL\],\s*isTargeted:\s*\$isDropTargeted', content) is not None)
card = block(content, 'private struct ResumeArchiveCard')
check('H4 a card reopens at the saved position and offers opening from the root',
      card is not None and start is not None and 'resume: false' in start and 'openAtRoot' in card)
check('H5 the toolbar search filters the start screen (one search field, no second field in the page)',
      start is not None and 'TextField' not in start and 'matches(query)' in start)

failed = [r for r in results if not r[1]]
for rule, ok, detail in results:
    print(('PASS ' if ok else 'FAIL ') + rule + (f' — {detail}' if detail and not ok else ''))
print(f'UI STRUCTURE: {len(results) - len(failed)} PASS / {len(failed)} FAIL')
sys.exit(1 if failed else 0)
