/**
 * image-wizard.js
 *
 * Entry point, serving the wizard's two journeys:
 *
 *   • the full one — mounted inline, one instance per .imageWizard element on
 *     the page (upload → cull → source → subject → details → finish);
 *   • the in-place one — a dialog opened over an article, driven by the
 *     triggers image-wizard-inplace.js binds. That file is REQUIRED here, not
 *     merely listed in the gadget definition: a package gadget executes only
 *     its main file, so anything else has to be pulled in explicitly or it
 *     never runs at all.
 *
 * Also published as mw.libs.imageWizard.open(), so a future trigger outside
 * this package (a gallery button, an "add another" action) can open the same
 * dialog without a second copy of any of this.
 *
 * (`Vue` is provided globally by the ResourceLoader `vue` dependency, same as
 * attraction-browser.js.)
 */

const Main          = require( './image-wizard-main.vue' );
const Dialog        = require( './image-wizard-dialog.vue' );
const DocEditor     = require( './image-doc-editor.vue' );
const Replace       = require( './image-wizard-replace.vue' );
const bindTriggers  = require( './image-wizard-inplace.js' );
const bindDocEditor = require( './image-doc-editor.js' );
const api           = require( './image-wizard-api.js' );

// Source links another site handed over (?iw-url=, see api.readHandover). Read
// once, here, because both journeys can take them and only one may: the full
// wizard when this page has one, otherwise the in-place dialog over the article.
const handover = api.readHandover( location.search );

const roots = document.querySelectorAll( '.imageWizard' );
roots.forEach( function ( el, i ) {
	// First wizard on the page only — two would each import the same photos.
	Vue.createMwApp( Main, { initialUrls: i === 0 ? handover : [] } ).mount( el );
} );
if ( roots.length && handover.length ) {
	api.clearHandover();
}

// The page for replacing the small Flickr copies already on the wiki.
document.querySelectorAll( '.flickrOriginals' ).forEach( function ( el ) {
	Vue.createMwApp( Replace, {} ).mount( el );
} );

// One dialog for the page, created on first use — the same lazy page-level mount
// image-lightbox.js makes, and for the same reason: only one can be open at a
// time, and an article should not carry the machinery until it is used.
let dialogVm = null;
function dialog() {
	if ( !dialogVm ) {
		const mount = document.createElement( 'div' );
		mount.className = 'imageWizardDialog';
		document.body.appendChild( mount );
		dialogVm = Vue.createMwApp( Dialog, {} ).mount( mount );
	}
	return dialogVm;
}

/**
 * Open the in-place journey.
 *
 * @param {Object} payload
 * @param {File[]} payload.files   the dropped/picked photos
 * @param {Object} payload.subject the wizard subject the page implies
 * @param {string} payload.page    the article to purge + reload afterwards
 * @param {string} payload.label   its display name, for the "not this?" escape
 * @param {Function} [payload.onDone] called with the published rows once the
 *   page is purged, in place of the reload. For a caller that draws its own DOM.
 */
function open( payload ) {
	dialog().open( payload );
}

// The file-page editor's own dialog, mounted on the same terms: lazily, once,
// at page level. Separate from the upload dialog above because the two are
// never open together and share no state — one adds a photo to an article, the
// other corrects what a File page says about a photo that already exists.
let editorVm = null;
function editorDialog() {
	if ( !editorVm ) {
		const mount = document.createElement( 'div' );
		mount.className = 'imageDocEditorDialog';
		document.body.appendChild( mount );
		editorVm = Vue.createMwApp( DocEditor, {} ).mount( mount );
	}
	return editorVm;
}

/**
 * Open the file-page editor.
 *
 * @param {Object} payload
 * @param {string} payload.title the File page to edit
 */
function openEditor( payload ) {
	editorDialog().open( payload );
}

mw.libs = mw.libs || {};
mw.libs.imageWizard = { open: open, openEditor: openEditor };

// The empty infobox slot and the empty gallery's prompt, wherever Lua rendered
// them on this page — and a handover, when the full wizard above didn't take it.
// No-ops on a page that has none of those.
bindTriggers( open, roots.length ? [] : handover );

// The "Edit file details" trigger {{Image documentation}} renders on File
// pages. A no-op everywhere else.
bindDocEditor( openEditor );
