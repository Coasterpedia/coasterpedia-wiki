/**
 * image-doc-editor.js
 *
 * Binds the "Edit file details" trigger {{Image documentation}} renders on File
 * pages, and hands it to the editor dialog.
 *
 * Exports the binder rather than running on load, for the same reason
 * image-wizard-inplace.js does: this is a package file of the ImageWizard
 * gadget and only the gadget's MAIN file executes, so image-wizard.js requires
 * this and passes in its own open().
 *
 * The trigger in the wikitext is a plain link to ?action=edit. That is what a
 * reader without this gadget, without JavaScript, or without the right to edit
 * is left holding, and enhancement never takes it away — it only intercepts the
 * click. A page where the gadget fails to load is a page that still has a
 * working edit link, not a dead button.
 *
 * @param {Function} openEditor called with { title }
 */
module.exports = function bindDocEditor( openEditor ) {
	'use strict';

	const TRIGGER = '.imageDocEdit';

	// Signed-out readers keep the plain link. The parser cache means the rendered
	// markup cannot vary by user, so this is where that distinction gets made —
	// and it is made HERE rather than after a click, because a dialog that opens
	// only to say "you can't do this" is worse than the link the user would
	// otherwise have followed. (The dialog re-checks rights properly on open;
	// this is just the cheap first pass.)
	if ( !mw.config.get( 'wgUserName' ) ) {
		return;
	}

	// File namespace only. The template renders the trigger under the same
	// condition, so this is belt-and-braces against a stray transclusion
	// elsewhere rather than the real gate.
	if ( mw.config.get( 'wgNamespaceNumber' ) !== 6 ) {
		return;
	}

	const triggers = document.querySelectorAll( TRIGGER );
	if ( !triggers.length ) {
		return;
	}

	const title = mw.config.get( 'wgPageName' );

	triggers.forEach( function ( el ) {
		el.classList.add( 'imageDocEdit--ready' );
		el.addEventListener( 'click', function ( ev ) {
			// Leave modified and non-primary clicks alone — opening the edit form
			// in a new tab is a thing people do deliberately.
			if ( ev.button !== 0 || ev.metaKey || ev.ctrlKey || ev.shiftKey || ev.altKey ) {
				return;
			}
			ev.preventDefault();
			openEditor( { title: title } );
		} );
	} );
};
