import 'dart:js_interop';

@JS('window.open')
external JSAny? _open(JSString url, JSString target, JSString features);
void openPaper() => _open(
  'https://ohiostate.pressbooks.pub/app/uploads/sites/45/2017/09/appel-hidden.pdf'
      .toJS,
  '_blank'.toJS,
  'noopener,noreferrer'.toJS,
);
