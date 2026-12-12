// @material/web component registrations. Import only what the app uses —
// never all.js. Bundled into application.js (data-turbo-track: reload), so
// customElements.define runs once per real page load; Turbo Drive
// navigations reuse the registry.
import '@material/web/textfield/outlined-text-field.js';
import '@material/web/select/outlined-select.js';
import '@material/web/select/select-option.js';
import '@material/web/checkbox/checkbox.js';
import '@material/web/button/filled-button.js';
import '@material/web/button/outlined-button.js';
import '@material/web/button/text-button.js';
import '@material/web/iconbutton/icon-button.js';
import '@material/web/icon/icon.js';
import '@material/web/progress/circular-progress.js';
import '@material/web/divider/divider.js';

// Don't let Turbo cache pages with open Material overlays — restoring a
// snapshot with a stuck-open menu/dialog leaves zombie UI.
document.addEventListener('turbo:before-cache', () => {
  document.querySelectorAll('md-menu[open]').forEach((el) => el.close());
  document.querySelectorAll('md-dialog[open]').forEach((el) => el.close());
});

import { submitOnEnter } from "./implicit_submit"
document.addEventListener('keydown', submitOnEnter);
