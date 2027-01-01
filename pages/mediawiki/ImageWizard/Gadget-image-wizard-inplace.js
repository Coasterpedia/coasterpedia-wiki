/**
 * image-wizard-inplace.js
 *
 * The in-place entry point: an empty image slot IS the first step of an upload.
 *
 * Binds the triggers Lua rendered and hands what it collects to the wizard.
 * Exports the binder rather than running on load, because this is a package
 * file of the ImageWizard gadget and only the gadget's MAIN file executes —
 * image-wizard.js requires this and passes in its own open().
 *
 * Triggers are anything carrying `imageWizardDrop`: today the empty infobox
 * slot (Module:Infobox's prompt) and the empty gallery's "no photos yet" line
 * (Module:ImageGallery). Each is a plain link to Special:UploadWizard in the
 * markup, which is what a reader without this gadget — or without the right to
 * upload — is left with. Enhancement never removes that.
 *
 * What the wizard needs to skip its Subject stage travels separately, in the
 * page-level `.imagewizard-subject` payload: one copy per page, emitted by the
 * infobox, read by whichever trigger fires. A trigger that depicts something
 * other than the page carries its own, in `data-imagewizard-subject` — a park
 * page's gap chips, each a ride at that park. A trigger with neither is left
 * alone.
 *
 * Each gallery "Upload a photo" button also gets a "From link" split, which
 * opens the same dialog on a link box instead of the file picker.
 *
 * A handover (?iw-url=, see api.readHandover) is the other way in: another site
 * links to the article with the source links in the query string, and the dialog
 * opens with those instead of files. It needs the subject payload but no trigger —
 * the article it names usually has a photo already. An article with no payload
 * sends the links on to the full wizard, which asks for the subject itself.
 *
 * @param {Function} openWizard called with { files | urls, linkEntry?, subject, locations, page, label }
 * @param {string[]} [handover] handed-over source links, already read off the URL
 */
module.exports = function bindTriggers( openWizard, handover ) {
	'use strict';

	const api = require( './image-wizard-api.js' );

	const TRIGGER = '.imageWizardDrop';
	const OVER    = 'imageWizardDrop--over';
	const PAYLOAD = '.imagewizard-subject';
	// A trigger's own subject, same shape as the page payload.
	const OWN_SUBJECT = 'data-imagewizard-subject';
	// Where the links go when this page can't preset a subject. Same page the
	// plain upload links Lua renders point at.
	const WIZARD_PAGE = 'Coasterpedia:Image Wizard';

	handover = handover || [];

	// Signed-out readers keep the plain link. The parser cache means the markup
	// cannot vary by user, so this is where that distinction gets made — and it
	// is made HERE rather than after a drop, because a drop that lands in a
	// dialog the user can't use is exactly the "effort spent before the no"
	// the pipeline design exists to avoid. (Rights beyond being logged in are
	// still checked inside the wizard, which can say so properly.)
	if ( !mw.config.get( 'wgUserName' ) ) {
		return;
	}

	const triggers = document.querySelectorAll( TRIGGER );
	if ( !triggers.length && !handover.length ) {
		return;
	}

	// The page's subject, parsed once. Losing it is survivable — the link still
	// works — so warn and stand down rather than throwing.
	let subject = null;
	const payloadEl = document.querySelector( PAYLOAD );
	if ( payloadEl ) {
		try {
			subject = JSON.parse( payloadEl.textContent.trim() );
		} catch ( e ) {
			mw.log.warn( 'ImageWizard: unparseable subject payload', e );
		}
	}
	if ( !subject || !subject.subject ) {
		subject = null;
		sendHandoverToWizard();
		// Triggers carrying their own subject still work on a page without one.
		if ( !Array.prototype.some.call( triggers, function ( el ) {
			return el.hasAttribute( OWN_SUBJECT );
		} ) ) {
			return;
		}
	}

	// Parsed once per trigger. A malformed one leaves that trigger a plain link.
	const ownSubjects = new WeakMap();
	function ownSubjectOf( el ) {
		if ( !ownSubjects.has( el ) ) {
			let own = null;
			try {
				own = JSON.parse( el.getAttribute( OWN_SUBJECT ) );
			} catch ( e ) {
				mw.log.warn( 'ImageWizard: unparseable trigger subject', e );
			}
			ownSubjects.set( el, own && own.subject ? own : null );
		}
		return ownSubjects.get( el );
	}

	/**
	 * What a photo dropped on this trigger depicts: its own subject, else the
	 * page's.
	 *
	 * @param {Element|null} el
	 * @return {Object|null}
	 */
	function subjectFor( el ) {
		if ( el && el.hasAttribute( OWN_SUBJECT ) ) {
			return ownSubjectOf( el );
		}
		return subject;
	}

	function sendHandoverToWizard() {
		// Already there (its wizard failed to mount, or the template is gone):
		// redirecting would only load this page again, forever.
		if ( !handover.length || mw.config.get( 'wgPageName' ) === WIZARD_PAGE.replace( / /g, '_' ) ) {
			return;
		}
		const base = ( mw.util && mw.util.getUrl ) ? mw.util.getUrl( WIZARD_PAGE ) :
			( mw.config.get( 'wgArticlePath' ) || '/wiki/$1' ).replace( '$1', WIZARD_PAGE.replace( / /g, '_' ) );
		// replace(), not href: Back from the wizard should return to wherever the
		// user came from, not to this article, which would only bounce them again.
		location.replace( base + ( base.indexOf( '?' ) === -1 ? '?' : '&' ) + api.handoverQuery( handover ) );
	}

	function imagesFrom( list ) {
		return Array.prototype.slice.call( list || [] ).filter( function ( f ) {
			return f && f.type && f.type.indexOf( 'image/' ) === 0;
		} );
	}

	/**
	 * The page's locations, with the one this trigger belongs to marked default.
	 *
	 * A gallery's per-location upload button carries `data-imagewizard-park` and
	 * `data-imagewizard-operator`, so a photo added from the "Flashback at Six
	 * Flags Over Texas" card defaults to that stint rather than today's park —
	 * the difference between an old photo landing in the right location group and
	 * the wrong one. It is only a default: the picker still lists every location
	 * and can be changed.
	 *
	 * Both halves are needed because a spell is named by a park OR by the showman
	 * who toured the ride, never both. Every travelling spell has an empty park,
	 * so matching on park alone would make them all look alike and hand the "with
	 * Oscar Bruch" button whichever park-less stint the list happened to hold
	 * first.
	 *
	 * A trigger with no such attribute (the infobox slot, the empty gallery's
	 * block) leaves the list untouched, so the wizard keeps its own
	 * current-location default.
	 *
	 * @param {Element|null} el the trigger that started this run
	 * @return {Array|null}
	 */
	function locationsFor( el ) {
		// The parks this ride has been at, when it has been at more than one — so
		// an old photo can be filed against the right one. Absent for a ride that
		// never moved.
		const list = subject.locations;
		if ( !Array.isArray( list ) || !list.length ) {
			return null;
		}
		if ( !el || !el.hasAttribute( 'data-imagewizard-park' ) ) {
			return list;
		}
		// '' is a real answer here, not a missing one: a travelling ride's current
		// stint has no park, and the attribute is emitted empty to say so.
		const wantPark = el.getAttribute( 'data-imagewizard-park' );
		// Absent on a gallery rendered before this attribute existed, which is why
		// it is read as '' rather than gating the match — an old park card still
		// matches on its park alone.
		const wantOperator = el.getAttribute( 'data-imagewizard-operator' ) || '';
		let matched = false;
		const marked = list.map( function ( loc ) {
			const park = ( loc && loc.park && loc.park.page ) || '';
			const operator = ( loc && loc.operator ) || '';
			if ( !matched && park === wantPark && operator === wantOperator ) {
				matched = true;
				return Object.assign( {}, loc, { isDefault: true } );
			}
			return loc;
		} );
		// No match means the gallery grouped photos under a spell the ride's own
		// history doesn't list. Fall back rather than guess.
		return matched ? marked : list;
	}

	// The trigger that started the current run. The OS file picker is one shared
	// input whose change event fires long after the click that opened it, so
	// which trigger was used has to be remembered rather than read off the event.
	let activeTrigger = null;

	function open( files ) {
		const s = subjectFor( activeTrigger );
		if ( !files.length || !s ) {
			return;
		}
		openWizard( {
			files:     files,
			subject:   s.subject,
			// The location picker is the page's: a ride's own history. A trigger
			// with its own subject has already named the one location.
			locations: s === subject ? locationsFor( activeTrigger ) : null,
			page:      s.page,
			label:     s.label
		} );
	}

	// One input for the whole page, reused: a click on a trigger is the same
	// intent as a drop, just sourced from the OS picker.
	let picker = null;
	function pick() {
		if ( !picker ) {
			picker = document.createElement( 'input' );
			picker.type = 'file';
			picker.accept = 'image/*';
			picker.multiple = true;
			picker.style.display = 'none';
			picker.addEventListener( 'change', function () {
				open( imagesFrom( picker.files ) );
				picker.value = '';
			} );
			document.body.appendChild( picker );
		}
		picker.click();
	}

	triggers.forEach( function ( el ) {
		// Nothing to preset from: it stays the plain link it was rendered as.
		if ( !subjectFor( el ) ) {
			return;
		}
		el.addEventListener( 'dragenter', function ( ev ) {
			ev.preventDefault();
			el.classList.add( OVER );
		} );
		// Without a preventDefault on dragover the drop never fires and the
		// browser navigates to the file instead — the one piece of drag-and-drop
		// that is not optional.
		el.addEventListener( 'dragover', function ( ev ) {
			ev.preventDefault();
			el.classList.add( OVER );
		} );
		// Moving onto a child (the icon, the link) fires dragleave on the zone
		// itself; without the containment check the highlight flickers off and on
		// as the cursor crosses its own contents.
		el.addEventListener( 'dragleave', function ( ev ) {
			if ( ev.relatedTarget && el.contains( ev.relatedTarget ) ) {
				return;
			}
			el.classList.remove( OVER );
		} );
		el.addEventListener( 'drop', function ( ev ) {
			ev.preventDefault();
			el.classList.remove( OVER );
			activeTrigger = el;
			open( imagesFrom( ev.dataTransfer && ev.dataTransfer.files ) );
		} );
		el.addEventListener( 'click', function ( ev ) {
			// Leave modified and non-primary clicks alone — opening the upload
			// form in a new tab is a thing people do deliberately.
			if ( ev.button !== 0 || ev.metaKey || ev.ctrlKey || ev.shiftKey || ev.altKey ) {
				return;
			}
			// Cancels the link navigation, and — for a button living inside a
			// CollapsibleCard's <summary> — the disclosure toggle that activating
			// anything inside a summary would otherwise fire.
			ev.preventDefault();
			activeTrigger = el;
			pick();
		} );
	} );

	// ── "From link" split ─────────────────────────────────────────────────
	// Every gallery "Upload a photo" button grows a chevron whose menu opens the
	// dialog on a link box instead of the file picker — single photos only, like
	// a handover. Built here rather than in Lua: only someone this gadget loaded
	// for can use it, and it reaches every parser-cached gallery at once.
	//
	// Card buttons sit inside their own trigger wrapper; the empty gallery's
	// button sits inside the block that IS the trigger. Either way the chevron's
	// clicks must stop short of that trigger (it would open the picker) and of a
	// card's <summary> (it would toggle the card).
	const SPLIT_BUTTONS = '.template-image-gallery__upload > .t-button, .template-image-gallery__prompt > .t-button';
	const icons = require( './icons.json' );

	function openLink( el ) {
		openWizard( {
			urls:      [],
			linkEntry: true,
			subject:   subject.subject,
			locations: locationsFor( el ),
			page:      subject.page,
			label:     subject.label
		} );
	}

	// One menu for the page, appended to <body>: the gallery clips its overflow,
	// and a menu inside a <summary> would toggle the card on every click.
	let menu = null;
	let menuOwner = null; // the toggle it is open for
	function closeMenu( refocus ) {
		if ( !menu || !menuOwner ) { return; }
		menu.hidden = true;
		menuOwner.setAttribute( 'aria-expanded', 'false' );
		if ( refocus ) { menuOwner.focus(); }
		menuOwner = null;
	}
	function onOutside( ev ) {
		if ( menuOwner && !menu.contains( ev.target ) && !menuOwner.contains( ev.target ) ) {
			closeMenu( false );
		}
	}
	function ensureMenu() {
		if ( menu ) { return menu; }
		menu = document.createElement( 'div' );
		menu.className = 'iw-splitmenu';
		menu.setAttribute( 'role', 'menu' );
		menu.hidden = true;
		const item = document.createElement( 'button' );
		item.type = 'button';
		item.className = 'iw-splitmenu__item';
		item.setAttribute( 'role', 'menuitem' );
		const link = icons.cdxIconLink;
		const path = typeof link === 'string' ? link : ( link.ltr || link.default || '' );
		item.innerHTML = '<svg class="iw-splitmenu__icon" viewBox="0 0 20 20" aria-hidden="true">' + path + '</svg>';
		item.appendChild( document.createTextNode( 'From link' ) );
		menu.appendChild( item );
		item.addEventListener( 'click', function () {
			const owner = menuOwner;
			closeMenu( false );
			if ( owner ) { openLink( owner.closest( TRIGGER ) ); }
		} );
		menu.addEventListener( 'keydown', function ( ev ) {
			if ( ev.key === 'Escape' ) {
				ev.preventDefault();
				closeMenu( true );
			} else if ( ev.key === 'Tab' ) {
				closeMenu( false );
			}
		} );
		document.body.appendChild( menu );
		document.addEventListener( 'pointerdown', onOutside, true );
		// Positioned once, against the viewport: moving it with the page is more
		// machinery than a menu this small is worth, so anything that moves the
		// toggle closes it instead.
		window.addEventListener( 'scroll', function () { closeMenu( false ); }, true );
		window.addEventListener( 'resize', function () { closeMenu( false ); } );
		return menu;
	}
	function openMenu( toggle ) {
		const m = ensureMenu();
		m.hidden = false;
		menuOwner = toggle;
		toggle.setAttribute( 'aria-expanded', 'true' );
		// Right edges aligned, below the split — kept on screen either way.
		const split = toggle.parentNode.getBoundingClientRect();
		const width = m.offsetWidth;
		m.style.top  = Math.round( split.bottom + 4 ) + 'px';
		m.style.left = Math.round( Math.max( 8, Math.min( split.right - width, window.innerWidth - width - 8 ) ) ) + 'px';
		m.querySelector( '.iw-splitmenu__item' ).focus();
	}

	// The split opens on the page's subject, so a page without one gets none.
	( subject ? document.querySelectorAll( SPLIT_BUTTONS ) : [] ).forEach( function ( btn ) {
		const split = document.createElement( 'span' );
		split.className = 'iw-split';
		btn.parentNode.insertBefore( split, btn );
		split.appendChild( btn );

		const toggle = document.createElement( 'button' );
		toggle.type = 'button';
		toggle.className = 'cdx-button cdx-button--action-progressive cdx-button--weight-normal ' +
			'cdx-button--size-small cdx-button--icon-only iw-split__toggle';
		toggle.setAttribute( 'aria-label', 'More ways to add a photo' );
		toggle.setAttribute( 'aria-haspopup', 'menu' );
		toggle.setAttribute( 'aria-expanded', 'false' );
		toggle.innerHTML = '<span class="cdx-icon cdx-icon--small iw-split__chevron" aria-hidden="true"></span>';
		split.appendChild( toggle );

		toggle.addEventListener( 'click', function ( ev ) {
			ev.preventDefault();
			ev.stopPropagation();
			if ( menuOwner === toggle ) {
				closeMenu( false );
			} else {
				closeMenu( false );
				openMenu( toggle );
			}
		} );
		toggle.addEventListener( 'keydown', function ( ev ) {
			if ( ev.key === 'ArrowDown' && menuOwner !== toggle ) {
				ev.preventDefault();
				closeMenu( false );
				openMenu( toggle );
			}
		} );
	} );

	// Opens straight away rather than on a trigger: following the link WAS the
	// intent. No trigger means no park card to default from, so the locations
	// keep the wizard's own current-location default.
	if ( handover.length && subject ) {
		openWizard( {
			urls:      handover,
			subject:   subject.subject,
			locations: locationsFor( null ),
			page:      subject.page,
			label:     subject.label
		} );
		api.clearHandover();
	}
};
