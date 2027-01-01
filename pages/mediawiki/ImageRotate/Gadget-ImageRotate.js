/**
 * image-rotate.js
 *
 * Adds "Rotate 90° right / left / 180°" actions to File pages. These are real
 * rotations: each one calls action=imagerotate, which rotates the file and
 * saves it as a new file revision, exactly as if someone had re-uploaded a
 * corrected version. There is no preview step and nothing client-side about the
 * result — the button writes.
 *
 * Because it writes, every rotation goes through a confirm() first and the page
 * is reloaded afterwards. Reload rather than DOM-patching the thumbnail: the new
 * revision changes the file history table, the metadata block and the thumbnail
 * URL at once, and reproducing all of that in JS would be three ways to show the
 * user something slightly stale.
 *
 * Gadget definition (note `package`, so require() works, and `codexIcons`, which
 * auto-generates the icons.json we pull the menu icons from):
 *   ImageRotate[ResourceLoader|package|dependencies=mediawiki.api,mediawiki.util|
 *     rights=upload|namespaces=6|
 *     codexIcons=cdxIconReload,cdxIconRestart,cdxIconRotate]|ImageRotate.js
 *
 * Scope is enforced twice over: the gadget definition restricts this to namespace
 * 6 and the `upload` right, and the entry check below repeats it so the file
 * still behaves if loaded some other way (debug=1, a personal common.js import).
 *
 * Server dependency — Thumbro 3.0.1 or later, which rotates JPEG, PNG, GIF and
 * WebP itself. JPEGs are rotated without loss if the server has jpegtran and
 * their size is a multiple of the JPEG block size, and otherwise saved again at
 * quality 95. Before 3.0.1 clicks fail with "libvips rotation not implemented",
 * surfaced by failureFrom().
 *
 * Un-rotatable: animated images, which Thumbro refuses rather than flatten to
 * one frame, handlers outside BitmapHandler (SVG, PDF/DjVu, audio, video) and
 * foreign-repo files. All are reported at click
 * time rather than pre-filtered, because Thumbro's canRotate() returns true
 * across the board — it does so to make core swap EXIF-oriented dimensions, not
 * to promise this API works — leaving nothing reliable to gate the buttons on.
 */

// Codex icon path data, auto-generated into icons.json by the gadget definition's
// `codexIcons=` list (same seam MapFullscreen uses). Each value is normally the
// <path> d-string; a few directional icons hand back an object of variants, so
// iconSvg() copes with both rather than assuming a bare string.
const icons = require( './icons.json' );

/**
 * A Codex icon as a self-contained <svg>, coloured with the surrounding text so
 * it matches the menu's native items in both light and dark. Codex icons use a
 * 20×20 viewBox; sizing to --size-icon keeps us in step with the skin's own
 * icons rather than pinning a hard 20px.
 *
 * @param {string|Object} icon Value from icons.json
 * @return {string} SVG markup, or '' when the icon is missing
 */
function iconSvg( icon ) {
	let path = icon;
	if ( icon && typeof icon === 'object' ) {
		// Directional/variant icons: prefer LTR, else the first string we find.
		path = icon.ltr || icon.default ||
			Object.keys( icon ).map( ( k ) => icon[ k ] ).find( ( v ) => typeof v === 'string' );
	}
	if ( typeof path !== 'string' || !path ) {
		return '';
	}
	return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20" ' +
		'width="20" height="20" fill="currentColor" aria-hidden="true" ' +
		'style="width:var(--size-icon,1.25rem);height:var(--size-icon,1.25rem)">' +
		path + '</svg>';
}

// Clockwise degrees, as the API defines them. 270 is the counter-clockwise case:
// action=imagerotate takes no negative values. Icons follow the turn direction:
// reload winds clockwise, restart winds counter-clockwise, rotate reads as a flip.
const ROTATIONS = [
	{ rotation: 90, portletId: 'ca-imagerotate-cw', label: 'Rotate 90° right', icon: icons.cdxIconReload },
	{ rotation: 270, portletId: 'ca-imagerotate-ccw', label: 'Rotate 90° left', icon: icons.cdxIconRestart },
	{ rotation: 180, portletId: 'ca-imagerotate-180', label: 'Rotate 180°', icon: icons.cdxIconRotate }
];

const title = mw.config.get( 'wgPageName' );

/**
 * Whether this page is one we can act on at all.
 *
 * wgArticleId of 0 means the File page exists as a description page that hasn't
 * been created, or — the case that matters — the file itself is on a foreign
 * repo and only rendered here. Either way there is nothing local to rotate.
 *
 * @return {boolean}
 */
function isRotatableFilePage() {
	return mw.config.get( 'wgNamespaceNumber' ) === 6 &&
		mw.config.get( 'wgArticleId' ) > 0 &&
		mw.config.get( 'wgAction' ) === 'view';
}

// Failures the API names only by message key, with no params to read the cause
// from. Without an entry here failureFrom() would show the reader the key.
const FAILURE_TEXT = {
	'thumbro-rotate-animated': 'Animated images can’t be rotated.',
	'apierror-filetypecannotberotated': 'This type of file can’t be rotated.'
};

/**
 * Pull a human-readable failure out of an imagerotate response.
 *
 * The API reports per-file failures inside a 200 response rather than as an API
 * error, so a request can "succeed" and still have rotated nothing. Without this
 * check, rotating an SVG — or anything on a wiki whose scaler can't rotate —
 * would show a success notice over an unchanged image.
 *
 * The detail sits in different places by formatversion. Under formatversion=2 a
 * failure carries an `errors` array of { message, params, code } whose readable
 * text is params[0] — the `message` key is often the generic `thumbnail_error`.
 * Failures with no params are looked up in FAILURE_TEXT.
 * Legacy responses carry a flat `errormessage`. Both are checked so the notice
 * names the specific cause.
 *
 * @param {Object} data
 * @return {string|null} null when the rotation actually happened
 */
function failureFrom( data ) {
	const entry = data && data.imagerotate && data.imagerotate[ 0 ];

	if ( !entry ) {
		return 'The wiki gave no answer for this file.';
	}
	if ( entry.result === 'Success' ) {
		return null;
	}

	// formatversion=2 error shape first.
	const err = Array.isArray( entry.errors ) && entry.errors[ 0 ];
	if ( err ) {
		if ( FAILURE_TEXT[ err.message ] ) {
			return FAILURE_TEXT[ err.message ];
		}
		if ( Array.isArray( err.params ) && err.params.length ) {
			return String( err.params[ 0 ] );
		}
		if ( err.message ) {
			return String( err.message );
		}
	}

	return entry.errormessage || entry.invalidreason ||
		'This file cannot be rotated.';
}

/**
 * Rotate the current file and reload.
 *
 * @param {number} rotation Clockwise degrees: 90, 180 or 270
 * @param {string} label Menu label, reused in the confirm and the notices
 */
function rotate( rotation, label ) {
	// eslint-disable-next-line no-alert
	if ( !confirm(
		label + '?\n\nThis saves a new version of ' + title +
		'. To undo it, go back to the earlier version in the file history.'
	) ) {
		return;
	}

	mw.notify( 'Rotating…', { tag: 'imagerotate' } );

	new mw.Api().postWithToken( 'csrf', {
		action: 'imagerotate',
		titles: title,
		rotation: rotation,
		formatversion: 2
	} ).then( function ( data ) {
		const failure = failureFrom( data );
		if ( failure ) {
			mw.notify( 'Couldn’t rotate the file: ' + failure, {
				tag: 'imagerotate',
				type: 'error'
			} );
			return;
		}

		mw.notify( 'Rotated. Reloading…', { tag: 'imagerotate' } );
		// action=purge in the query string so the reload shows the new thumbnail
		// rather than a cached one — rotation keeps the same file name, and
		// therefore often the same thumbnail URL.
		window.location.href = mw.util.getUrl( title, { action: 'purge' } );
	}, function ( code, result ) {
		// Rejection path: permissions, rate limits, a stale token, network. The
		// API's own message is more useful than anything we'd write here.
		const message = ( result && result.error && result.error.info ) || code ||
			'unknown error';
		mw.notify( 'Couldn’t rotate the file: ' + message, {
			tag: 'imagerotate',
			type: 'error'
		} );
	} );
}

if ( isRotatableFilePage() ) {
	ROTATIONS.forEach( function ( spec ) {
		const link = mw.util.addPortletLink(
			'p-cactions',
			'#',
			spec.label,
			spec.portletId,
			spec.label + ' (saves a new version of this file)'
		);

		if ( !link ) {
			return;
		}

		// addPortletLink returns the <li>; the icon goes at the start of its <a>,
		// where the menu's flex row already reserves a gap before the label. Skin
		// CSS does the rest, so this stays a no-op visual when the skin has no such
		// row (the SVG just sits inline ahead of the text).
		const svg = iconSvg( spec.icon );
		const anchor = link.querySelector( 'a' );
		if ( svg && anchor ) {
			anchor.insertAdjacentHTML( 'afterbegin', svg );
		}

		link.addEventListener( 'click', function ( ev ) {
			ev.preventDefault();
			rotate( spec.rotation, spec.label );
		} );
	} );
}
