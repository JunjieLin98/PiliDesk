#include "webview_navigation_guard.h"
#include <cassert>

int main() {
  using pilidesk::IsWebViewNavigationAllowed;
  using pilidesk::IsTrustedNoteDocument;
  assert(IsWebViewNavigationAllowed(L"https://www.bilibili.com/", true));
  assert(IsWebViewNavigationAllowed(L"HTTP://example.invalid:8080/path", true));
  assert(IsWebViewNavigationAllowed(L"https://[::1]:8443/", true));
  assert(IsWebViewNavigationAllowed(L"about:blank", true));
  assert(!IsWebViewNavigationAllowed(L"https://", true));
  assert(!IsWebViewNavigationAllowed(L"https:///local", true));
  assert(!IsWebViewNavigationAllowed(L"https://user@host/", true));
  assert(!IsWebViewNavigationAllowed(L"https://host\\@example.invalid/", true));
  assert(!IsWebViewNavigationAllowed(L"file:/C:/synthetic.txt", true));
  assert(!IsWebViewNavigationAllowed(L"file:/C:/synthetic.txt", false));
  assert(!IsWebViewNavigationAllowed(L"ms-settings:", false));
  assert(!IsWebViewNavigationAllowed(L"javascript:alert(1)", true));
  assert(!IsWebViewNavigationAllowed(L"bilibili://browser", true));
  assert(!IsWebViewNavigationAllowed(L"data:text/html,hello", true));
  assert(IsWebViewNavigationAllowed(L"data:text/html,hello", false));
  assert(IsWebViewNavigationAllowed(L"blob:https://example.invalid/token", false));
  assert(!IsWebViewNavigationAllowed(L"blob:https://example.invalid/token", true));
  assert(!IsWebViewNavigationAllowed(L"https://host/\n", true));
  assert(IsTrustedNoteDocument(L"https://www.bilibili.com/h5/note-app/view?oid=1"));
  assert(IsTrustedNoteDocument(L"https://WWW.BILIBILI.COM/h5/note-app"));
  assert(!IsTrustedNoteDocument(L"https://www.bilibili.com.fixture.invalid/h5/note-app"));
  assert(!IsTrustedNoteDocument(L"https://www.bilibili.com/h5/note-application"));
  assert(!IsTrustedNoteDocument(L"http://www.bilibili.com/h5/note-app"));
  assert(!IsTrustedNoteDocument(L"https://user@www.bilibili.com/h5/note-app"));
}
