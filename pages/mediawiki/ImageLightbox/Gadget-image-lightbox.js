/**
 * image-lightbox.js
 *
 * One overlay for the page, opened by three kinds of trigger:
 *   - a gallery grid cell → that location's photos, scoped (never leaves the
 *     group it was opened from); on a park page, a tile → that attraction's
 *     photos from the park, and "view all" → every tile's, each photo once;
 *   - the infobox "+N photos" chip → the whole subject, as a contact-sheet grid;
 *   - the infobox lead image → the whole subject, opened on that photo instead of
 *     MediaWiki's MultimediaViewer.
 *
 * The two infobox surfaces are independent of the in-body gallery: the infobox
 * emits its own whole-subject payload and this file mounts the overlay at page
 * level, so the chip and lead image work with no {{Image gallery}} present.
 *
 * The load-bearing rule is that a scoped lightbox never leaves the location
 * group it was opened from — Module:ImageGallery renders one grid and one
 * payload per location to match. The whole-subject surfaces are the deliberate
 * exception: the infobox has one image and one chip, so its overlay opens the
 * whole ride, sectioned by park rather than scoped to one.
 *
 * Progressive enhancement: every cell and the lead image are already links to
 * their File pages, so without this gadget the page works minus the overlay.
 *
 * (`Vue` is provided globally by the ResourceLoader `vue` dependency.)
 */

const Overlay = require( './image-lightbox-overlay.vue' );

const GALLERY = '.template-image-gallery';
const GROUP   = '.template-image-gallery__group';
const CELL    = '.template-image-gallery__cell';
const MORE    = 'template-image-gallery__cell--more';
const DATA    = '.imagelightbox-data';
const MOUNT   = '.imageLightbox';

// The infobox's whole-subject payload: every documented photo of the page's
// subject, sectioned by park (current first). Emitted by the infobox itself so
// the two surfaces below do not depend on a gallery being on the page.
const SUBJECT = '.imagelightbox-subject';

// Infobox "+N photos" chip: opens the whole subject as a grid.
const ALL_TRIGGER = '.imageLightboxAll';
// Infobox lead image: opens the overlay on that photo instead of MMV.
const LEAD_TRIGGER = '.imageLightboxLead';

/**
 * Parse a payload element's JSON, or null if it will not parse.
 *
 * A description that slipped past the module's sanitiser is the realistic way
 * this breaks. Losing the overlay is survivable — the cells and the lead image
 * are still links — so warn and stand down rather than throwing.
 *
 * @param {Element} el
 * @return {Object|null}
 */
function parsePayload( el ) {
	try {
		return JSON.parse( el.textContent.trim() );
	} catch ( e ) {
		mw.log.warn( 'ImageLightbox: unparseable payload', e );
		return null;
	}
}

// Parsed group payloads, keyed by the group element. A group's JSON never
// changes after render, so parsing it once per group beats once per click.
const parsed = new WeakMap();

/**
 * The photo set for one group, or null if it has none.
 *
 * Two shapes. A location group carries `photos`: one location of one ride. A
 * park card carries `sections`: one per tile, each an attraction (or the park
 * itself) as photographed at that park, and a tile's cell names its section.
 * Where tiles share photos it also carries `viewAll`, the sections "view all"
 * opens instead, holding each photo once.
 *
 * @param {Element} groupEl
 * @return {Object|null}
 */
function readGroup( groupEl ) {
	if ( parsed.has( groupEl ) ) {
		return parsed.get( groupEl );
	}
	const dataEl = groupEl.querySelector( DATA );
	let data = dataEl ? parsePayload( dataEl ) : null;
	if ( data && !Array.isArray( data.photos ) && !Array.isArray( data.sections ) ) {
		data = null;
	}
	parsed.set( groupEl, data );
	return data;
}

/**
 * One location group as a single-section set.
 *
 * @param {Object} group
 * @return {Object}
 */
function oneSection( group ) {
	return {
		subject: group.subject,
		sections: [ {
			park:     group.park,
			// A travelling spell has no park; the showman is what names it.
			operator: group.operator,
			era:      group.era,
			photos:   group.photos
		} ]
	};
}

/**
 * Every location in a gallery, in the order the article shows them — current
 * parks first, then former, because that ordering is decided in Lua and the DOM
 * preserves it. Used only as the fallback for the infobox surfaces when a page
 * carries a gallery but no whole-subject payload of its own.
 *
 * @param {Element} gallery
 * @return {Object|null}
 */
function allSections( gallery ) {
	const sections = [];
	let subject = '';
	gallery.querySelectorAll( GROUP ).forEach( function ( groupEl ) {
		const group = readGroup( groupEl );
		if ( group && group.sections ) {
			subject = subject || group.subject;
			( group.viewAll || group.sections ).forEach( function ( section ) {
				if ( section.photos && section.photos.length ) {
					sections.push( section );
				}
			} );
		} else if ( group && group.photos.length ) {
			subject = subject || group.subject;
			sections.push( {
				park:     group.park,
				operator: group.operator,
				era:      group.era,
				photos:   group.photos
			} );
		}
	} );
	return sections.length ? { subject: subject, sections: sections } : null;
}

/**
 * The flat position of a file title within a set (the index `open()` steps by),
 * or -1 if the file is not in the set — e.g. a manual infobox image that was
 * never authored as a documented photo.
 *
 * @param {Object} set
 * @param {string} title
 * @return {number}
 */
function flatIndexOf( set, title ) {
	let idx = 0;
	for ( let s = 0; s < set.sections.length; s++ ) {
		const photos = set.sections[ s ].photos;
		for ( let i = 0; i < photos.length; i++ ) {
			if ( photos[ i ].title === title ) {
				return idx;
			}
			idx++;
		}
	}
	return -1;
}

// One overlay for the whole page, created on first use. Reuses a server-rendered
// .imageLightbox mount when a gallery emitted one, otherwise creates its own — so
// the infobox surfaces do not depend on a gallery being present. A single shared
// overlay is enough: open() replaces the set outright, and only one lightbox can
// be open at a time.
let overlayVm = null;
function overlay() {
	if ( !overlayVm ) {
		let mount = document.querySelector( MOUNT );
		if ( !mount ) {
			mount = document.createElement( 'div' );
			mount.className = MOUNT.slice( 1 );
			document.body.appendChild( mount );
		}
		overlayVm = Vue.createMwApp( Overlay, {} ).mount( mount );
	}
	return overlayVm;
}

// The whole-subject set for the infobox triggers, parsed once. Prefers the
// infobox's own payload; falls back to a gallery on the page when only that is
// present (e.g. a manual {{Image gallery}} with no participating infobox).
let subjectResolved = false;
let subjectValue = null;
function subjectSet() {
	if ( !subjectResolved ) {
		subjectResolved = true;
		const el = document.querySelector( SUBJECT );
		const data = el ? parsePayload( el ) : null;
		if ( data && Array.isArray( data.sections ) ) {
			subjectValue = data;
		} else {
			const gallery = document.querySelector( GALLERY );
			subjectValue = gallery ? allSections( gallery ) : null;
		}
	}
	return subjectValue;
}

/** True for a plain primary click — no modifier, no middle/right button. */
function isPlainClick( ev ) {
	return ev.button === 0 && !ev.metaKey && !ev.ctrlKey && !ev.shiftKey && !ev.altKey;
}

/** Make a bare div behave as a button for keyboard users. */
function asButton( el ) {
	el.setAttribute( 'role', 'button' );
	el.setAttribute( 'tabindex', '0' );
	el.addEventListener( 'keydown', function ( ev ) {
		if ( ev.key === 'Enter' || ev.key === ' ' ) {
			ev.preventDefault();
			el.click();
		}
	} );
}

// ── Galleries: per-group scoped opens + the "view all" tile ──────────────────
document.querySelectorAll( GALLERY ).forEach( function ( gallery ) {
	// Delegated, so it covers cells the overlay never saw and survives a
	// re-render of the grid.
	gallery.addEventListener( 'click', function ( ev ) {
		// Leave modified and non-primary clicks alone: opening the File page in a
		// new tab is a thing readers do deliberately.
		if ( !isPlainClick( ev ) ) {
			return;
		}
		const cell = ev.target.closest( CELL );
		if ( !cell || !gallery.contains( cell ) ) {
			return;
		}
		// The group the cell sits in, not the gallery — this is the scoping.
		const groupEl = cell.closest( GROUP );
		if ( !groupEl ) {
			return;
		}
		const group = readGroup( groupEl );
		if ( !group ) {
			return;
		}
		// The "view all" tile opens the contact sheet; a photo opens that photo.
		const asGrid = cell.classList.contains( MORE ) ? 'grid' : 'photo';
		const index = Number( cell.dataset.imageGalleryIndex ) || 0;
		if ( group.sections ) {
			// A park card: a tile opens its own attraction's photos from here,
			// "view all" the whole card — one section per tile, or `viewAll`'s
			// own when tiles share photos, so each is in it once.
			let set = group;
			if ( asGrid === 'grid' && Array.isArray( group.viewAll ) ) {
				set = { subject: group.subject, summary: group.summary, sections: group.viewAll };
			} else if ( asGrid !== 'grid' ) {
				const section = group.sections[ Number( cell.dataset.imageGallerySection ) ];
				if ( !section ) {
					return;
				}
				set = { subject: group.subject, sections: [ section ] };
			}
			ev.preventDefault();
			overlay().open( set, index, asGrid );
			return;
		}
		if ( group.photos.length === 0 ) {
			return;
		}
		ev.preventDefault();
		overlay().open( oneSection( group ), index, asGrid );
	} );

	// The "view all" tile is a bare div in the markup, because without this gadget
	// it does nothing and advertising a dead button to assistive tech would be a
	// lie. Once we are here it is genuinely a button, so say so.
	gallery.querySelectorAll( '.' + MORE ).forEach( asButton );
} );

// ── Infobox "+N photos" chip: the whole subject, as a grid ───────────────────
document.querySelectorAll( ALL_TRIGGER ).forEach( function ( trigger ) {
	trigger.addEventListener( 'click', function ( ev ) {
		if ( !isPlainClick( ev ) ) {
			return;
		}
		const set = subjectSet();
		if ( !set ) {
			return;
		}
		ev.preventDefault();
		// The grid is the point of the chip — it says "N photos", so it opens the
		// sheet that shows them (open() falls back to a single photo when there is
		// only one to lay out).
		overlay().open( set, 0, 'grid' );
	} );
	// The chip is a bare div too; give it button semantics for the keyboard.
	asButton( trigger );
} );

// ── Infobox lead image: the whole subject, opened on that photo ──────────────
// Bound in the CAPTURE phase, on an ancestor of the file link, so it runs before
// MediaWiki's MultimediaViewer bubble-phase handler on that link and can suppress
// it with stopPropagation. A click that landed on the chip is left to the chip
// handler above — hence the early bail rather than swallowing it here.
document.querySelectorAll( LEAD_TRIGGER ).forEach( function ( trigger ) {
	trigger.addEventListener( 'click', function ( ev ) {
		if ( ev.target.closest( ALL_TRIGGER ) ) {
			return;
		}
		if ( !isPlainClick( ev ) ) {
			return;
		}
		const set = subjectSet();
		if ( !set ) {
			return;
		}
		// The displayed file should always be in the set: Module:ImageGallery
		// adopts a hand-set image that is not one of the subject's documented
		// photos, precisely so the lead has a position to open on. When it is
		// not — a second infobox lower down the page, whose own manual image the
		// first one's payload never described — stand down and let
		// MultimediaViewer show the photo that was actually clicked. Opening the
		// set at index 0 instead is how a click on PortAventura Park's Dragon
		// Khan photo used to produce an unrelated shot of the park.
		const idx = flatIndexOf( set, trigger.getAttribute( 'data-lightbox-file' ) );
		if ( idx < 0 ) {
			return;
		}
		ev.preventDefault();
		ev.stopPropagation();
		overlay().open( set, idx, 'photo' );
	}, true );
} );
