<template>
	<!--
		Teleported so the overlay is a child of <body> rather than of the article.
		z-index is only comparable within a stacking context, and any ancestor
		with a transform, filter, opacity < 1, or contain would both trap
		position: fixed and make our 400 local — leaving the overlay pinned under
		the skin chrome no matter how high the number went. Hoisting it out means
		the gallery can sit inside any wrapper an editor builds and the overlay
		still lands on top.
	-->
	<Teleport to="body">
	<div
		v-if="isOpen"
		ref="root"
		class="ilb"
		role="dialog"
		aria-modal="true"
		:aria-label="dialogLabel"
		tabindex="-1"
		@click.self="close"
		@keydown="onKeydown"
	>
		<div class="ilb__bar">
			<!--
				In photo mode the location tracks the photo on screen, so crossing
				from one park to the next in an all-locations set announces itself
				rather than silently changing what you are looking at. In grid mode
				a multi-location set has its headers inside the sheet, so naming one
				location up here would contradict them.
			-->
			<div class="ilb__where">
				<span class="ilb__subject">{{ barSubject }}</span>
				<template v-if="!isGrid || sections.length === 1">
					<span v-if="where" class="ilb__park">{{ where }}</span>
					<span v-if="era" class="ilb__era">{{ era }}</span>
				</template>
				<!-- A park card says what its sections are in words ("12 attractions
					and the park"); a ride's history counts locations. -->
				<span v-else class="ilb__park">{{ summary || ( sections.length + ' locations' ) }}</span>
			</div>
			<span class="ilb__counter" aria-live="polite">
				<template v-if="isGrid">{{ photos.length }} photos</template>
				<template v-else>{{ index + 1 }} / {{ photos.length }}</template>
			</span>
			<!-- Only worth a toggle when there is more than one photo to lay out. -->
			<button
				v-if="photos.length > 1"
				class="ilb__btn ilb__toggle"
				:aria-pressed="isGrid ? 'true' : 'false'"
				:aria-label="isGrid ? 'Back to photo' : 'Show all as grid'"
				:title="isGrid ? 'Back to photo' : 'Show all as grid'"
				@click="toggleGrid"
			>
				<svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" focusable="false">
					<path v-if="!isGrid" fill="currentColor"
						d="M3 3h8v8H3zm10 0h8v8h-8zM3 13h8v8H3zm10 0h8v8h-8z" />
					<path v-else fill="currentColor"
						d="M3 4h18v16H3zm2 2v12h14V6z" />
				</svg>
			</button>
			<button class="ilb__btn ilb__close" aria-label="Close" @click="close">
				<span aria-hidden="true">&times;</span>
			</button>
		</div>

		<!--
			Grid mode. Shows exactly the set that was opened and nothing more:
			"view all" on the Adventure Cove row is Adventure Cove, while the
			infobox's single button is every location the ride has stood at. A
			multi-location sheet is broken up by location with the same headers
			the in-article gallery uses, so a relocated ride reads as a history
			rather than as one undifferentiated pile of photographs.

			Headers are suppressed below two sections, matching the gallery's own
			floor — a ride that never moved does not need telling where it is.
		-->
		<div v-if="isGrid" ref="sheet" class="ilb__sheet">
			<section
				v-for="section in sections"
				:key="section.subject + '|' + ( section.park || section.operator || '?' )"
				class="ilb__section"
			>
				<div v-if="sections.length > 1" class="ilb__sectionhead">
					<!--
						Omitted, not filled with a placeholder, when the section names
						neither a park nor a showman: its era chip already says
						"location not recorded", and saying it twice in one header
						reads as two different facts.
					-->
					<!-- A park card's sections are attractions at one park, so each is
						headed by what it shows, not where. -->
					<span v-if="section.subject" class="ilb__sectionpark">{{ section.subject }}</span>
					<span v-else-if="whereOf( section )" class="ilb__sectionpark">
						{{ capitalise( whereOf( section ) ) }}
					</span>
					<span v-if="section.era" class="ilb__era">{{ section.era }}</span>
					<span class="ilb__sectioncount">{{ section.photos.length }}</span>
				</div>

				<div class="ilb__grid">
					<button
						v-for="( photo, i ) in section.photos"
						:key="photo.title"
						class="ilb__thumb"
						:data-thumb-cell="section.offset + i"
						:aria-label="photo.caption || ( 'Photo ' + ( i + 1 ) + ' of ' + section.photos.length )"
						@click="openPhoto( section.offset + i )"
					>
						<!--
							The same wait cue as the stage, at thumbnail scale. The cell
							already holds its space, so all that is missing is whether a
							photo is still coming or the slot is simply empty — the thing
							a reader on a slow connection cannot otherwise tell. Both
							appear 200ms in, so a sheet drawn from cache never flashes
							a grid of rings.

							Only for a cell the sheet has actually asked for. One that is
							still queued is not loading, and saying so in three hundred
							cells at once would be both untrue and a great deal of
							animation for something nobody is looking at.
						-->
						<template v-if="wantedThumbs[ section.offset + i ] && !loadedThumbs[ section.offset + i ]">
							<div class="ilb__thumb-spinner" aria-hidden="true"></div>
							<!-- The spinner's stand-in under motion off; see the stylesheet. -->
							<div class="ilb__thumb-loading" aria-hidden="true">Loading…</div>
						</template>
						<img
							v-if="wantedThumbs[ section.offset + i ] && thumbUrlFor( photo, section.offset + i )"
							:src="thumbUrlFor( photo, section.offset + i )"
							:alt="photo.caption || ''"
							:data-thumb="section.offset + i"
							class="ilb__thumb-img"
							:class="{ 'ilb__thumb-img--loading': !loadedThumbs[ section.offset + i ] }"
							:loading="thumbsObserved ? null : 'lazy'"
							@load="markThumbLoaded( section.offset + i )"
							@error="onThumbError( section.offset + i )"
						>
					</button>
				</div>
			</section>
		</div>

		<div v-if="!isGrid" class="ilb__stage">
			<button
				v-if="photos.length > 1"
				class="ilb__btn ilb__nav ilb__nav--prev"
				aria-label="Previous photo"
				@click="step( -1 )"
			>
				<span aria-hidden="true">&lsaquo;</span>
			</button>

			<!--
				Swipe lives on the frame rather than the stage so a touch that
				starts on a nav arrow stays a button press: below 640px the arrows
				are positioned over the photo, and they are children of the stage,
				not of this. The frame is also the window the strip runs behind, so
				it clips.
			-->
			<div
				ref="frame"
				class="ilb__frame"
				@touchstart="onTouchStart"
				@touchmove="onTouchMove"
				@touchend="onTouchEnd"
				@touchcancel="cancelSwipe"
			>
				<!--
					The strip, not the photo, is what moves. Its neighbours are
					rendered either side of the one on screen, so a drag uncovers
					the next photograph as the finger travels instead of the set
					cutting to it once the gesture is over. Take the motion away and
					the reader can no longer see which way the set runs or that the
					photo arriving is the one they pulled in, which is the test a
					transition has to pass (DR-007 §3).

					Keyed by position in the flat list rather than by slot, so the
					element that was the neighbour is the same element once it is
					the one on screen. That is what lets the strip re-centre under
					it without a remount, and so without a flash.
				-->
				<div
					ref="track"
					class="ilb__track"
					:class="{ 'ilb__track--settling': settling }"
					:style="trackStyle"
				>
					<div
						v-for="slide in slides"
						:key="slide.i"
						class="ilb__slide"
						:style="{ '--ilb-pos': String( slide.pos ) }"
						:aria-hidden="slide.pos !== 0 ? 'true' : null"
					>
						<!-- '' is a file the API could not describe: nothing is
							coming, so no wait cue. The caption still links its page. -->
						<template v-if="!loadedIndexes[ slide.i ] && fileUrlFor( slide.photo ) !== ''">
							<div class="ilb__spinner" aria-hidden="true"></div>
							<!-- The spinner's stand-in under reduced motion; see the stylesheet. -->
							<div class="ilb__loading" aria-hidden="true">Loading photo…</div>
						</template>
						<img
							v-if="fileUrlFor( slide.photo )"
							:src="fileUrlFor( slide.photo )"
							:alt="slide.photo.caption || ( 'Photo of ' + subject )"
							:data-slide="slide.i"
							class="ilb__img"
							:class="{ 'ilb__img--loading': !loadedIndexes[ slide.i ] }"
							@load="markLoaded( slide.i )"
							@error="markLoaded( slide.i )"
						>
					</div>
				</div>
			</div>

			<button
				v-if="photos.length > 1"
				class="ilb__btn ilb__nav ilb__nav--next"
				aria-label="Next photo"
				@click="step( 1 )"
			>
				<span aria-hidden="true">&rsaquo;</span>
			</button>
		</div>

		<div v-if="!isGrid" class="ilb__caption">
			<p v-if="current.caption" class="ilb__desc">{{ current.caption }}</p>
			<p class="ilb__meta">
				<span v-if="current.author" class="ilb__author">{{ current.author }}</span>
				<span v-if="current.date" class="ilb__date">{{ current.date }}</span>
				<!-- Licence lives in templates on the File page, and is empty on
				     97.9% of Images rows, so the caption links through to the
				     authority rather than reprinting a field that is not there. -->
				<a class="ilb__filelink" :href="fileUrl" target="_blank" rel="noopener">
					File page &amp; licence
				</a>
			</p>
		</div>
	</div>
	</Teleport>
</template>

<script>
/**
 * image-lightbox-overlay.vue
 *
 * The overlay itself. Opened imperatively by image-lightbox.js — which owns the
 * DOM wiring — rather than by props, because the triggers are server-rendered
 * grid cells that Vue does not manage.
 *
 * One overlay serves every location group in its gallery but holds only one
 * group's photos at a time: `open()` replaces the set outright, and stepping
 * wraps within it rather than continuing into another location's photos. That
 * makes the per-location contract visible.
 */
const { defineComponent } = require( 'vue' );

// Cap on the width we ask MediaWiki to render. Beyond this the file is
// effectively full-resolution for a screen, and the bytes stop buying anything.
const MAX_WIDTH = 1600;

// Width for grid thumbnails. Cells render around 150px, so this is ~2x for
// dense screens. Must be one of the wiki's thumbnail steps: MediaWiki rounds
// every width up to a step (the API turns 320 into 330), so any other number
// names a file that never exists and every direct URL misses.
const THUMB_WIDTH = 330;

// Photo URLs come from api.php, never Special:FilePath. Cloudflare challenges
// every /wiki/Special: URL from a reader with no session cookie, and an <img>
// cannot answer a challenge, so logged-out readers got a broken image. One
// request per photo, as FilePath was: the API renders a missing thumbnail
// before answering (about a second each), so batching cold files serialises
// them, and fifty in one request runs past the gateway's timeout.
const API_PARAMS = {
	action: 'query',
	format: 'json',
	formatversion: '2',
	prop: 'imageinfo',
	iiprop: 'url',
	redirects: '1'
};

// How many thumbnails the sheet fetches at once.
//
// A thumbnail not already on the image host is an API request, which is a PHP
// round trip — so what is being rationed here is the wiki's
// round trips, not bandwidth. Left to the browser, a park sheet issues thirty
// or more together and they queue behind one another, so the first row lands no
// sooner than the last: measured on Cedar Point's 352 photos with cold
// thumbnails, the first photo appeared at 820ms and a screenful at 1170ms.
// Held to a dozen in flight the same set gave 417ms and 644ms. Filling the
// whole sheet takes longer this way, which is the right trade — nobody is
// waiting on cell three hundred.
const THUMB_CONCURRENCY = 12;

// How far outside the sheet a cell is fetched. Comfortably inside the browser's
// own lazy-loading threshold, so a cell this releases is one the browser will
// fetch at once rather than defer back — the gate is the only thing holding
// anything up.
const THUMB_MARGIN = '600px';

// When a released thumbnail is treated as never arriving and its slot handed to
// the next cell. A request that neither loads nor errors — a dropped connection
// mid-sheet — would otherwise hold its slot for good and stall everything below
// it. The cell keeps its spinner; only the slot is reclaimed.
const THUMB_STALL_MS = 10000;

/**
 * MD5 of a string, lower-case hex.
 *
 * Here to address the image host directly: MediaWiki files it under a
 * directory named for the first two hex digits of the MD5 of their storage
 * key, and that is the one part of a thumbnail's URL that cannot be read off
 * the page. See directThumbUrl.
 *
 * Hashes UTF-8 bytes, not code units — a name with an accent in it lands in
 * the wrong directory otherwise.
 *
 * @param {string} input
 * @return {string} 32 hex characters
 */
function md5( input ) {
	const msg = new TextEncoder().encode( input );
	const n = msg.length;
	const words = new Int32Array( ( ( ( n + 8 ) >> 6 ) + 1 ) * 16 );
	for ( let i = 0; i < n; i++ ) {
		words[ i >> 2 ] |= msg[ i ] << ( ( i % 4 ) * 8 );
	}
	words[ n >> 2 ] |= 0x80 << ( ( n % 4 ) * 8 );
	words[ words.length - 2 ] = n * 8;

	const S = [
		7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
		5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
		4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
		6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
	];
	// The algorithm's constants are defined as this function of sin, so they
	// are derived rather than carried as a table of sixty-four magic numbers.
	const K = new Int32Array( 64 );
	for ( let i = 0; i < 64; i++ ) {
		K[ i ] = Math.floor( Math.abs( Math.sin( i + 1 ) ) * 4294967296 );
	}

	let a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
	for ( let chunk = 0; chunk < words.length; chunk += 16 ) {
		let A = a0, B = b0, C = c0, D = d0;
		for ( let i = 0; i < 64; i++ ) {
			let F, g;
			if ( i < 16 ) {
				F = ( B & C ) | ( ~B & D );
				g = i;
			} else if ( i < 32 ) {
				F = ( D & B ) | ( ~D & C );
				g = ( 5 * i + 1 ) % 16;
			} else if ( i < 48 ) {
				F = B ^ C ^ D;
				g = ( 3 * i + 5 ) % 16;
			} else {
				F = C ^ ( B | ~D );
				g = ( 7 * i ) % 16;
			}
			F = ( F + A + K[ i ] + words[ chunk + g ] ) | 0;
			A = D;
			D = C;
			C = B;
			B = ( B + ( ( F << S[ i ] ) | ( F >>> ( 32 - S[ i ] ) ) ) ) | 0;
		}
		a0 = ( a0 + A ) | 0;
		b0 = ( b0 + B ) | 0;
		c0 = ( c0 + C ) | 0;
		d0 = ( d0 + D ) | 0;
	}

	const hex = function ( x ) {
		let out = '';
		for ( let i = 0; i < 4; i++ ) {
			out += ( ( x >> ( i * 8 ) ) & 255 ).toString( 16 ).padStart( 2, '0' );
		}
		return out;
	};
	return hex( a0 ) + hex( b0 ) + hex( c0 ) + hex( d0 );
}

/**
 * Percent-encode one path segment the way MediaWiki does.
 *
 * encodeURIComponent leaves !'()* alone and MediaWiki does not, and a URL that
 * differs by one character from the one the wiki's own <img> asked for is a
 * cache miss even though both resolve to the same file. Ride names are full of
 * apostrophes and brackets, so this is most of the set, not an edge of it.
 *
 * @param {string} segment
 * @return {string}
 */
function encodeSegment( segment ) {
	return encodeURIComponent( segment ).replace( /[!'()*]/g, function ( c ) {
		return '%' + c.charCodeAt( 0 ).toString( 16 ).toUpperCase();
	} );
}

// How far a finger must travel before the gesture commits to an axis. Below
// this a touch is still a tap — a reader steadying their thumb on the photo
// moves it a few pixels, and stealing that as a swipe would make the arrows
// unusable. Once the axis is decided it is not revisited for that touch, so a
// swipe that drifts diagonally still tracks horizontally.
const AXIS_LOCK = 12;

// Distance that counts as a swipe, as a share of the viewport and clamped, so
// the gesture asks for the same fraction of a phone and of a tablet. The
// clamps matter more than the fraction: below 44px a scroll-ish drag starts
// changing photos, above 96px a deliberate swipe on a large screen does not.
const SWIPE_FRACTION = 0.18;
const SWIPE_MIN = 44;
const SWIPE_MAX = 96;

// A flick — short, fast, and shorter than the distance threshold — is the other
// way people swipe, and the only way on a photo that fills the screen. Below
// this duration the shorter FLICK_DISTANCE applies instead.
const FLICK_MS = 300;
const FLICK_DISTANCE = 20;

// How long to hold the strip before treating it as landed. Outlasts
// --transition-duration-medium (250ms), which is what the stylesheet gives the
// settle. A timer rather than transitionend, which a background tab and a
// zeroed duration both never fire (DR-007 §4.5).
const SETTLE_MS = 300;

module.exports = exports = defineComponent( {
	name: 'ImageLightboxOverlay',

	data: function () {
		return {
			isOpen: false,
			// 'photo' | 'grid'. Both modes render the same `photos` array, so
			// the per-location scoping is shared rather than reimplemented.
			mode: 'photo',
			// The set on show, as an ordered list of location sections. One
			// section is a single "view all" row; several is the whole ride's
			// history, which is what the infobox's single button will open.
			// Everything else — the flat photo list, stepping, the counter — is
			// derived from this, so the two modes cannot disagree about scope.
			sections: [],
			index: 0,
			subject: '',
			// The set in words, for the bar over a multi-section sheet. Empty
			// for a ride, whose sections are counted as locations.
			summary: '',
			// Which photos have finished loading, keyed by position in the flat
			// list. Per photo rather than one flag because the strip holds three
			// at once, and the one arriving has its own state to show.
			loadedIndexes: {},
			// The same for the contact sheet's thumbnails, kept separate because
			// a loaded thumbnail says nothing about whether the full-size photo
			// behind it has arrived — sharing one map would suppress the stage's
			// own wait cue for every photo the reader had already seen in grid.
			loadedThumbs: {},
			// Which cells the sheet has asked the server for, same keying. A
			// thumbnail gets its src only once it is in here — see pumpThumbs.
			wantedThumbs: {},
			// Cells whose derived image-host URL did not resolve and which have
			// been sent to the API instead. See useApiThumb.
			fallbackThumbs: {},
			// URLs the API has given, keyed "<width>|<name>". '' is a file it
			// could not describe; a key not yet here is still being asked for.
			urls: {},
			// Whether the sheet is deciding for itself what to fetch. When it
			// is, the cells drop loading="lazy": two things rationing the same
			// requests means the browser can sit on one the gate has already
			// released, and the slot it holds is not freed until the stall
			// timer gives up on it.
			thumbsObserved: false,
			width: MAX_WIDTH,
			// The touch in progress, or null. Holds where it started, when, and
			// which axis it committed to; `dragging`/`offset` are the part the
			// render reads, kept separate so a vertical or multi-touch gesture
			// never moves the strip at all.
			touch: null,
			dragging: false,
			// Where the strip sits relative to the photo it is centred on, in
			// pixels. The finger writes it during a drag; the settle writes the
			// pitch it is travelling to.
			offset: 0,
			// True only while the strip is easing to `offset` — the one window
			// in which it carries a transition. See `trackStyle`.
			settling: false,
			// The step the settle in flight will commit on landing, or 0 for a
			// swipe that fell short and is easing home.
			pendingDir: 0,
			settleTimer: null,
			// Which side the strip's single neighbour hangs on when the set has
			// exactly two photos. See `slides`. Written when a gesture picks a
			// direction and left alone after: derived from the offset instead,
			// it would flip to the other side the instant a swipe that fell
			// short was sent home, yanking the photo out of view rather than
			// easing it.
			side: 1,
			// Where focus came from, so closing can put it back. Without this a
			// keyboard reader is returned to the top of the document every time
			// they close a photo.
			returnFocus: null
		};
	},

	/**
	 * The thumbnail queue's own state. Deliberately not in data(): nothing here
	 * is rendered, and a queue that is shifted once per arriving photo has no
	 * business driving the reactivity system.
	 */
	created: function () {
		// Flat indexes waiting for a slot, nearest the viewport first.
		this.thumbQueue = [];
		this.thumbsInFlight = 0;
		// One stall timer per cell currently holding a slot. Its presence is
		// also the record that the cell holds one.
		this.thumbTimers = {};
		this.thumbObserver = null;
		// Learned on first open rather than here: this component is mounted at
		// page level and may be created before the article's own images are in
		// the DOM, and one null reading would otherwise stand for the session.
		this.thumbBase = null;
		// API requests in flight, by the same key as `urls`.
		this.urlRequests = {};
		// Bumped by every open(), so an answer for a set that has since been
		// replaced does not mark a cell of the new one.
		this.generation = 0;
	},

	beforeUnmount: function () {
		this.resetThumbQueue();
	},

	computed: {
		isGrid: function () {
			return this.mode === 'grid';
		},

		/** Every photo in the set, in section order — what stepping walks. */
		photos: function () {
			return this.sections.reduce( function ( all, section ) {
				return all.concat( section.photos );
			}, [] );
		},

		/** The section the photo on screen belongs to. */
		currentSection: function () {
			for ( let i = this.sections.length - 1; i >= 0; i-- ) {
				if ( this.index >= this.sections[ i ].offset ) {
					return this.sections[ i ];
				}
			}
			return null;
		},

		/**
		 * Where the photo on screen was taken, in words: "at Alton Towers" for a
		 * park, "with Oscar Bruch" for a travelling spell, '' when the section
		 * names neither.
		 *
		 * A section carries a park OR an operator, never both — a ride standing at
		 * a park is not touring with anyone — so this is a choice, not a join.
		 */
		where: function () {
			return this.currentSection ? this.whereOf( this.currentSection ) : '';
		},

		era: function () {
			return this.currentSection ? ( this.currentSection.era || '' ) : '';
		},

		/**
		 * What the photo on screen shows. A park card's section names its own
		 * attraction ("Galactica", then "at Alton Towers"); a ride's sections are
		 * all the one ride, named by the set. Over a multi-section sheet it is
		 * the set's name, since no one section is on screen.
		 */
		barSubject: function () {
			const one = !this.isGrid || this.sections.length === 1;
			return ( one && this.currentSection && this.currentSection.subject ) || this.subject;
		},

		current: function () {
			return this.photos[ this.index ] || {};
		},

		fileUrl: function () {
			return this.current.title ? mw.util.getUrl( this.current.title ) : '';
		},

		dialogLabel: function () {
			return 'Photos of ' + this.barSubject + ( this.where ? ' ' + this.where : '' );
		},

		/**
		 * Where the strip sits.
		 *
		 * 1:1 with the finger rather than damped: the photograph is the thing
		 * being moved, and anything else reads as lag. Stepping wraps, so there
		 * is no end of the set to rubber-band against — every direction is a
		 * real move.
		 *
		 * translate3d rather than translateX to keep the strip on the
		 * compositor: three photographs at screen resolution are more than the
		 * main thread should be repainting per frame of a drag.
		 */
		trackStyle: function () {
			return { transform: 'translate3d(' + this.offset + 'px, 0, 0)' };
		},

		/**
		 * The photos on the strip: the one on screen at position 0, and its
		 * neighbours at -1 and 1. Position is a slot, not an index — the strip
		 * is re-centred after every move, so the photo on screen is always 0.
		 *
		 * A set of two is the exception. Its previous and next photo are the
		 * same photograph, which cannot be in two slots at once, so only the
		 * side being pulled from is rendered. It swaps sides mid-drag if the
		 * finger reverses, which is invisible: both slots are off screen until
		 * the strip moves towards one of them.
		 */
		slides: function () {
			const n = this.photos.length;
			if ( n === 0 ) {
				return [];
			}
			const slot = function ( pos ) {
				const i = ( ( this.index + pos ) % n + n ) % n;
				return { pos: pos, i: i, photo: this.photos[ i ] };
			}.bind( this );

			if ( n === 1 ) {
				return [ slot( 0 ) ];
			}
			if ( n === 2 ) {
				return [ slot( 0 ), slot( this.side ) ];
			}
			return [ slot( -1 ), slot( 0 ), slot( 1 ) ];
		}
	},

	methods: {
		/**
		 * Where one section's photos were taken, in words. See the `where`
		 * computed; a method as well because the contact sheet needs it per
		 * section, not just for the one on screen.
		 *
		 * @param {Object} section
		 * @return {string} "at <park>", "with <showman>", or ''
		 */
		whereOf: function ( section ) {
			if ( !section ) {
				return '';
			}
			if ( section.park ) {
				return 'at ' + section.park;
			}
			// "with", not "at": a showman is who ran the ride, not somewhere it
			// stood. Plain text — Images.Operator is a String, not a page.
			if ( section.operator ) {
				return 'with ' + section.operator;
			}
			return '';
		},

		/**
		 * Sentence-case, for the section headers — which start a line, where the
		 * top bar's copy runs on from the subject name.
		 *
		 * @param {string} text
		 * @return {string}
		 */
		capitalise: function ( text ) {
			return text ? text.charAt( 0 ).toUpperCase() + text.slice( 1 ) : '';
		},

		/**
		 * Show one location group's photos, starting at `index`.
		 *
		 * @param {Object} set { subject, summary?, sections: [ { subject?, park, operator, era, photos } ] }
		 * @param {number} index Position within the flattened photo list
		 * @param {string} [mode] 'grid' to open on the contact sheet, else 'photo'
		 */
		open: function ( set, index, mode ) {
			// Offsets are stamped once at open rather than recomputed per render:
			// they are what maps a thumbnail's position inside its section back
			// to the flat index that stepping and the counter use.
			let offset = 0;
			this.sections = ( set.sections || [] ).map( function ( section ) {
				const withOffset = {
					subject:  section.subject || '',
					park:     section.park || '',
					operator: section.operator || '',
					era:      section.era || '',
					photos:   section.photos || [],
					offset:   offset
				};
				offset += withOffset.photos.length;
				return withOffset;
			} );

			this.subject = set.subject || '';
			this.summary = set.summary || '';
			this.index   = this.clamp( index );
			this.loadedIndexes = {};
			this.loadedThumbs = {};
			this.wantedThumbs = {};
			this.fallbackThumbs = {};
			this.generation++;
			// A failure may have been a dropped connection; give it another go.
			Object.keys( this.urls ).forEach( function ( key ) {
				if ( this.urls[ key ] === '' ) {
					delete this.urls[ key ];
				}
			}.bind( this ) );
			this.resetThumbQueue();
			this.resetSwipe();
			// A single photo has nothing to lay out, so a grid of one is just a
			// worse photo view — fall back rather than honouring the request.
			this.mode    = ( mode === 'grid' && this.photos.length > 1 ) ? 'grid' : 'photo';

			// Asked for once per open rather than per photo: mid-session the
			// viewport rarely changes, and a stable width means the browser
			// reuses its cache when stepping back and forth.
			this.width = Math.min(
				MAX_WIDTH,
				Math.round( window.innerWidth * ( window.devicePixelRatio || 1 ) )
			);

			if ( this.thumbBase === null ) {
				this.thumbBase = this.learnThumbBase();
			}

			this.returnFocus = document.activeElement;
			this.isOpen = true;
			document.body.classList.add( 'ilb-open' );

			this.$nextTick( function () {
				if ( this.$refs.root ) {
					this.$refs.root.focus();
				}
				if ( this.isGrid ) {
					this.observeThumbs();
				} else {
					this.syncLoaded();
					this.preload();
				}
			}.bind( this ) );
		},

		/** Switch between the contact sheet and the single-photo view. */
		toggleGrid: function () {
			this.resetSwipe();
			this.mode = this.isGrid ? 'photo' : 'grid';
			this.$nextTick( function () {
				this.keepFocus();
				if ( this.isGrid ) {
					this.observeThumbs();
					return;
				}
				// The sheet is gone; its observer is watching detached cells.
				this.resetThumbQueue();
				this.syncLoaded();
				this.preload();
			}.bind( this ) );
		},

		/**
		 * Open one photo from the grid.
		 *
		 * @param {number} i Position within photos
		 */
		openPhoto: function ( i ) {
			this.resetSwipe();
			this.resetThumbQueue();
			this.index = this.clamp( i );
			this.mode  = 'photo';
			this.$nextTick( function () {
				this.keepFocus();
				this.syncLoaded();
				this.preload();
			}.bind( this ) );
		},

		/**
		 * Note that one of the strip's photos has arrived.
		 *
		 * @param {number} i Position in the flat photo list
		 */
		markLoaded: function ( i ) {
			if ( !this.loadedIndexes[ i ] ) {
				this.loadedIndexes[ i ] = true;
			}
		},

		/**
		 * Note that one of the sheet's thumbnails has arrived, and let the next
		 * one start. An error counts as arriving: the slot is what matters, and
		 * a file that will not render is not going to on a second look.
		 *
		 * @param {number} i Position in the flat photo list
		 */
		markThumbLoaded: function ( i ) {
			if ( !this.loadedThumbs[ i ] ) {
				this.loadedThumbs[ i ] = true;
			}
			this.freeThumbSlot( i );
		},

		/**
		 * Watch the sheet's cells so the queue is fed in the order the reader
		 * will actually reach them, rather than in document order. A reader who
		 * jumps to the bottom of a park sheet should not be waiting behind three
		 * hundred cells they scrolled straight past.
		 */
		observeThumbs: function () {
			this.resetThumbQueue();
			const sheet = this.$refs.sheet;
			if ( !sheet ) {
				return;
			}
			if ( typeof IntersectionObserver !== 'function' ) {
				// Without an observer there is no way to tell which cells are
				// near: ask for all of them and hand the decision back to the
				// browser's own lazy loading, which is what this did before the
				// gate. Slower to the first photo, but never a sheet of empty
				// cells.
				this.thumbsObserved = false;
				this.releaseAllThumbs();
				return;
			}
			this.thumbsObserved = true;

			// The top of the sheet is asked for outright rather than waited for.
			// A fresh sheet always opens scrolled to the top, so these are the
			// cells the reader is about to look at whatever the observer says;
			// its first callback costs a frame, and a document that is hidden
			// gets no callback at all — an overlay restored in a background tab
			// would otherwise sit empty until it was looked at.
			for ( let i = 0; i < THUMB_CONCURRENCY && i < this.photos.length; i++ ) {
				this.queueThumb( i );
			}
			this.pumpThumbs();

			this.thumbObserver = new IntersectionObserver( function ( entries ) {
				entries.forEach( function ( entry ) {
					const i = Number( entry.target.dataset.thumbCell );
					if ( entry.isIntersecting ) {
						this.queueThumb( i );
					} else {
						this.dropThumb( i );
					}
				}.bind( this ) );
				this.pumpThumbs();
			}.bind( this ), { root: sheet, rootMargin: THUMB_MARGIN } );

			Array.prototype.forEach.call(
				sheet.querySelectorAll( '[ data-thumb-cell ]' ),
				function ( cell ) {
					this.thumbObserver.observe( cell );
				}.bind( this )
			);
		},

		/** Ask for one cell, if it has not been asked for or queued already. */
		queueThumb: function ( i ) {
			if ( this.wantedThumbs[ i ] || this.thumbQueue.indexOf( i ) !== -1 ) {
				return;
			}
			this.thumbQueue.push( i );
		},

		/**
		 * Drop a cell that left the margin before its turn came. A fast scroll
		 * would otherwise leave the queue full of cells nobody is looking at,
		 * and the ones now on screen waiting behind them.
		 *
		 * @param {number} i
		 */
		dropThumb: function ( i ) {
			const at = this.thumbQueue.indexOf( i );
			if ( at !== -1 ) {
				this.thumbQueue.splice( at, 1 );
			}
		},

		/** Start as many queued thumbnails as the gate allows. */
		pumpThumbs: function () {
			let released = false;
			while ( this.thumbsInFlight < THUMB_CONCURRENCY && this.thumbQueue.length ) {
				const i = this.thumbQueue.shift();
				if ( this.wantedThumbs[ i ] ) {
					continue;
				}
				this.wantedThumbs[ i ] = true;
				this.thumbsInFlight++;
				this.thumbTimers[ i ] = setTimeout(
					this.freeThumbSlot.bind( this, i ), THUMB_STALL_MS
				);
				if ( !this.fallbackThumbs[ i ] && !this.directThumbUrl( this.photos[ i ] ) ) {
					this.useApiThumb( i );
				}
				released = true;
			}
			if ( released ) {
				// A thumbnail already in cache can be complete before Vue has
				// its load handler on it, and a slot that is never freed stalls
				// every cell below it. See syncThumbs.
				this.$nextTick( this.syncThumbs );
			}
		},

		/**
		 * Hand this cell's slot to the next in the queue. Safe to call twice —
		 * the timer's presence is what says the slot is still held.
		 *
		 * @param {number} i
		 */
		freeThumbSlot: function ( i ) {
			if ( !this.thumbTimers[ i ] ) {
				return;
			}
			clearTimeout( this.thumbTimers[ i ] );
			delete this.thumbTimers[ i ];
			this.thumbsInFlight = Math.max( 0, this.thumbsInFlight - 1 );
			this.pumpThumbs();
		},

		/** The no-observer fallback: ask for the lot at once. */
		releaseAllThumbs: function () {
			this.photos.forEach( function ( photo, i ) {
				this.wantedThumbs[ i ] = true;
				if ( !this.directThumbUrl( photo ) ) {
					this.useApiThumb( i );
				}
			}.bind( this ) );
		},

		/** Stop watching, and forget what was queued or in flight. */
		resetThumbQueue: function () {
			if ( this.thumbObserver ) {
				this.thumbObserver.disconnect();
				this.thumbObserver = null;
			}
			Object.keys( this.thumbTimers ).forEach( function ( i ) {
				clearTimeout( this.thumbTimers[ i ] );
			}.bind( this ) );
			this.thumbTimers = {};
			this.thumbQueue = [];
			this.thumbsInFlight = 0;
		},

		/**
		 * The thumbnails' equivalent of syncLoaded, and the usual case rather
		 * than the exception: the sheet asks for the same thumbnail URLs the
		 * in-article gallery already drew, so most cells are served from cache
		 * and complete before Vue has a load handler on them. Without this they
		 * would sit at opacity 0 behind a ring that never stops.
		 */
		syncThumbs: function () {
			const sheet = this.$refs.sheet;
			if ( !sheet ) {
				return;
			}
			Array.prototype.forEach.call( sheet.querySelectorAll( 'img' ), function ( img ) {
				if ( !img.complete ) {
					return;
				}
				// `complete` is true for an image that failed as well as one
				// that arrived, so it cannot stand alone: taking it at face
				// value marks a missed URL as loaded and the cell never gets
				// its second try, staying blank for good.
				if ( img.naturalWidth > 0 ) {
					this.markThumbLoaded( Number( img.dataset.thumb ) );
				} else {
					this.onThumbError( Number( img.dataset.thumb ) );
				}
			}.bind( this ) );
		},

		/**
		 * Reconcile the loading flags against the elements' own state.
		 *
		 * An already-cached photo can finish loading before Vue attaches the
		 * load handler, so the event never fires and the img would sit at
		 * opacity 0 permanently — an invisible photo in a working lightbox.
		 * Every photo the strip pulls in was rendered as a neighbour first, so
		 * this is the common case rather than an edge one.
		 */
		syncLoaded: function () {
			const track = this.$refs.track;
			if ( !track ) {
				return;
			}
			Array.prototype.forEach.call( track.querySelectorAll( 'img' ), function ( img ) {
				if ( img.complete ) {
					this.markLoaded( Number( img.dataset.slide ) );
				}
			}.bind( this ) );
		},

		close: function () {
			// Leaving the photo view unmounts the strip mid-gesture, so touchend
			// never arrives and a stale drag would be waiting on the next open.
			this.resetSwipe();
			this.resetThumbQueue();
			this.isOpen = false;
			document.body.classList.remove( 'ilb-open' );
			if ( this.returnFocus && this.returnFocus.focus ) {
				this.returnFocus.focus();
			}
			this.returnFocus = null;
		},

		/**
		 * Move to the neighbouring photo, wrapping inside the current group, by
		 * sliding the strip to it. The arrows and the arrow keys come through
		 * here too, so a photo always arrives from the side of the set it
		 * actually lives on.
		 *
		 * @param {number} delta
		 */
		step: function ( delta ) {
			if ( this.photos.length < 2 ) {
				return;
			}
			// A second press mid-flight lands the first rather than queueing
			// behind it: the reader is asking for the photo after this one, not
			// for a longer animation.
			if ( this.settling ) {
				this.finishSettle();
			}
			const dir = delta < 0 ? -1 : 1;
			this.side = dir;
			if ( this.motionOff() ) {
				this.advance( dir );
				return;
			}
			this.pendingDir = dir;
			this.settling = true;
			this.offset = -dir * this.pitch();
			this.settleTimer = setTimeout( this.finishSettle.bind( this ), SETTLE_MS );
		},

		/**
		 * Land the strip: drop its transition and re-centre it on the photo it
		 * has travelled to, in the one render.
		 *
		 * Both halves have to happen together. Re-centring while the transition
		 * is still on the element would animate the strip straight back over
		 * the move it just made.
		 */
		finishSettle: function () {
			clearTimeout( this.settleTimer );
			this.settleTimer = null;
			const dir = this.pendingDir;
			this.pendingDir = 0;
			this.settling = false;
			this.offset = 0;
			if ( dir ) {
				this.advance( dir );
			}
		},

		/**
		 * Move the index, with no motion of its own — what the strip has
		 * already shown, made true.
		 *
		 * @param {number} dir -1 or 1
		 */
		advance: function ( dir ) {
			const n = this.photos.length;
			if ( n < 2 ) {
				return;
			}
			this.index = ( ( this.index + dir ) % n + n ) % n;
			this.$nextTick( function () {
				this.syncLoaded();
				this.preload();
			}.bind( this ) );
		},

		/**
		 * How far the strip travels to bring a neighbour into place: measured
		 * between two slides rather than computed, so the gap between
		 * photographs stays a stylesheet decision and the two cannot disagree
		 * about it. Read off the track's children, which are in document order
		 * — a template ref inside v-for is not guaranteed to be.
		 *
		 * @return {number} Pixels
		 */
		pitch: function () {
			const track = this.$refs.track;
			if ( track && track.children.length > 1 ) {
				const measured = Math.abs(
					track.children[ 1 ].getBoundingClientRect().left -
					track.children[ 0 ].getBoundingClientRect().left
				);
				if ( measured > 1 ) {
					return measured;
				}
			}
			const frame = this.$refs.frame;
			return frame ? frame.getBoundingClientRect().width : window.innerWidth;
		},

		/**
		 * Reduced motion, or Citizen's performance mode. Both zero every
		 * transition with !important, so the settle would be a 300ms wait on a
		 * strip that had already jumped — step straight to the photo instead
		 * (DR-007 §2).
		 *
		 * @return {boolean}
		 */
		motionOff: function () {
			return window.matchMedia( '( prefers-reduced-motion: reduce )' ).matches ||
				document.documentElement.classList.contains( 'citizen-feature-performance-mode-clientpref-1' );
		},

		/**
		 * Begin a candidate swipe.
		 *
		 * A second finger means a pinch — the browser's zoom, which the frame's
		 * touch-action deliberately leaves alone — so the swipe stands down
		 * rather than fighting it for the gesture.
		 *
		 * @param {TouchEvent} ev
		 */
		onTouchStart: function ( ev ) {
			// Catching the strip while it is still settling lands it and starts
			// the next drag from where it stopped, rather than fighting a
			// transition for the next 300ms.
			if ( this.settling ) {
				this.finishSettle();
			}
			if ( this.photos.length < 2 || ev.touches.length !== 1 ) {
				this.cancelSwipe();
				return;
			}
			const t = ev.touches[ 0 ];
			this.touch = { x: t.clientX, y: t.clientY, at: Date.now(), axis: null };
			this.dragging = false;
			this.offset = 0;
		},

		/**
		 * Track the finger, once it has said which way it is going.
		 *
		 * No preventDefault: the frame's `touch-action: pan-y pinch-zoom` has
		 * already told the browser that horizontal movement here is ours, which
		 * leaves these listeners passive and the scroll thread free.
		 *
		 * @param {TouchEvent} ev
		 */
		onTouchMove: function ( ev ) {
			if ( !this.touch ) {
				return;
			}
			if ( ev.touches.length > 1 ) {
				this.cancelSwipe();
				return;
			}
			const t  = ev.touches[ 0 ];
			const dx = t.clientX - this.touch.x;
			const dy = t.clientY - this.touch.y;

			if ( !this.touch.axis ) {
				if ( Math.abs( dx ) < AXIS_LOCK && Math.abs( dy ) < AXIS_LOCK ) {
					return;
				}
				this.touch.axis = Math.abs( dx ) > Math.abs( dy ) ? 'x' : 'y';
			}
			if ( this.touch.axis !== 'x' ) {
				return;
			}
			this.dragging = true;
			this.offset = dx;
			this.side = dx > 0 ? -1 : 1;
		},

		/** Commit the swipe, or let the strip fall back into place. */
		onTouchEnd: function () {
			if ( !this.touch || this.touch.axis !== 'x' ) {
				this.cancelSwipe();
				return;
			}
			const dx      = this.offset;
			const elapsed = Date.now() - this.touch.at;
			const far     = Math.abs( dx ) >= Math.min(
				SWIPE_MAX,
				Math.max( SWIPE_MIN, window.innerWidth * SWIPE_FRACTION )
			);
			const flicked = elapsed <= FLICK_MS && Math.abs( dx ) >= FLICK_DISTANCE;

			this.touch = null;
			this.dragging = false;
			if ( far || flicked ) {
				// Dragging left pulls the next photo in from the right, matching
				// every other photo viewer and the direction of the nav arrows.
				// The strip carries on from wherever the finger let go of it.
				this.step( dx < 0 ? 1 : -1 );
			} else {
				this.cancelSwipe();
			}
		},

		/**
		 * Decline the gesture: ease the strip back onto the photo it started
		 * on, so a swipe that fell short reads as refused rather than dropped.
		 */
		cancelSwipe: function () {
			this.touch = null;
			this.dragging = false;
			if ( !this.offset || this.motionOff() ) {
				this.resetSwipe();
				return;
			}
			this.pendingDir = 0;
			this.settling = true;
			this.offset = 0;
			this.settleTimer = setTimeout( this.finishSettle.bind( this ), SETTLE_MS );
		},

		/**
		 * Tear the gesture down with no motion at all, for the cases where the
		 * strip is about to stop being on screen — closing, or switching to the
		 * contact sheet. An in-flight step is dropped with it: the reader has
		 * left the photo view, so landing on the next photo would be a move
		 * they never see.
		 */
		resetSwipe: function () {
			clearTimeout( this.settleTimer );
			this.settleTimer = null;
			this.touch = null;
			this.dragging = false;
			this.settling = false;
			this.pendingDir = 0;
			this.offset = 0;
		},

		clamp: function ( i ) {
			i = Number( i ) || 0;
			if ( i < 0 ) {
				return 0;
			}
			return i >= this.photos.length ? 0 : i;
		},

		/**
		 * The stage-sized URL for one photo: undefined while the API is being
		 * asked, '' if it could not describe the file. See preload, which asks.
		 *
		 * @param {Object} photo
		 * @return {string|undefined}
		 */
		fileUrlFor: function ( photo ) {
			if ( !photo || !photo.name ) {
				return '';
			}
			return this.urls[ this.width + '|' + photo.name ];
		},

		/**
		 * Ask the API where one file is at one width, once per session. The
		 * answer is a thumbnail of the nearest step at or above the width, or
		 * the original when the file is narrower than that.
		 *
		 * @param {Object} photo
		 * @param {number} width
		 * @return {Promise} Settles once `urls` holds the answer
		 */
		resolveUrl: function ( photo, width ) {
			const key = width + '|' + photo.name;
			if ( key in this.urls ) {
				return Promise.resolve();
			}
			if ( !this.urlRequests[ key ] ) {
				const query = new URLSearchParams( Object.assign( {
					iiurlwidth: String( width ),
					titles: 'File:' + photo.name
				}, API_PARAMS ) );
				this.urlRequests[ key ] = fetch( mw.util.wikiScript( 'api' ) + '?' + query )
					.then( function ( res ) {
						return res.ok ? res.json() : null;
					} )
					.catch( function () {
						return null;
					} )
					.then( function ( data ) {
						const page = data && data.query && data.query.pages && data.query.pages[ 0 ];
						const info = page && page.imageinfo && page.imageinfo[ 0 ];
						this.urls[ key ] = ( info && ( info.thumburl || info.url ) ) || '';
						delete this.urlRequests[ key ];
					}.bind( this ) );
			}
			return this.urlRequests[ key ];
		},

		/**
		 * Where this wiki's thumbnails are served from, learned from one the
		 * page already has — "https://images.coasterpedia.net/thumb/" or
		 * whatever it turns out to be. Nothing in mw.config carries the upload
		 * path, and hard-coding a host into a gadget is how a gadget breaks
		 * silently the day the host moves. A page with no thumbnail on it at
		 * all gives '', and every cell asks the API.
		 *
		 * @return {string|null} Base ending in "/thumb/"
		 */
		learnThumbBase: function () {
			const imgs = document.querySelectorAll( 'img[ src*="/thumb/" ]' );
			for ( let i = 0; i < imgs.length; i++ ) {
				const src = imgs[ i ].currentSrc || imgs[ i ].src || '';
				const at = src.indexOf( '/thumb/' );
				if ( at !== -1 && /^https?:\/\//.test( src ) ) {
					return src.slice( 0, at + '/thumb/'.length );
				}
			}
			// Nothing to learn from on this page. Empty rather than null, so
			// open() does not look again on every open of a page that has no
			// thumbnail to read; directThumbUrl treats it as unusable either way.
			return '';
		},

		/**
		 * The image host's own URL for one thumbnail, or null if it cannot be
		 * worked out.
		 *
		 * Asking the API is a PHP request, and a park
		 * sheet asking for three hundred of them queues them all behind the
		 * wiki rather than the image host. Addressing the host directly is what
		 * makes a large sheet open at all promptly; the shape of the URL is
		 * MediaWiki's, so it is reconstructed rather than looked up:
		 *
		 *   <base>/<h[0]>/<h[0..1]>/<Name>/<width>px-<Name>.webp
		 *
		 * with h the MD5 of the underscored name. The trailing .webp is this
		 * wiki's own thumbnail format — its <img> tags carry it — and is left
		 * off a file that is WebP already.
		 *
		 * The image host has no 404 handler, so this only hits a thumbnail
		 * something has already rendered: an earlier sheet, or the API's own
		 * answer to an earlier miss. A file narrower than THUMB_WIDTH (served
		 * as the original) and SVG or GIF (not converted) miss too. Every miss
		 * goes to the API through onThumbError, and after one reader has
		 * opened a sheet the next one's cells all hit.
		 *
		 * @param {Object} photo
		 * @return {string|null}
		 */
		directThumbUrl: function ( photo ) {
			if ( !this.thumbBase || !photo || !photo.name ) {
				return null;
			}
			const name = photo.name.replace( / /g, '_' );
			const hash = md5( name );
			const enc  = encodeSegment( name );
			const leaf = THUMB_WIDTH + 'px-' + enc +
				( /\.webp$/i.test( name ) ? '' : '.webp' );
			return this.thumbBase + hash.charAt( 0 ) + '/' + hash.slice( 0, 2 ) +
				'/' + enc + '/' + leaf;
		},

		/**
		 * Grid-sized variant of the same file: the image host directly where
		 * that can be worked out, and the API's answer where it cannot or
		 * where the direct URL has already been tried and missed. Undefined
		 * while the API is being asked, and the cell draws no <img> until then.
		 *
		 * @param {Object} photo
		 * @param {number} i Position in the flat photo list
		 * @return {string|undefined}
		 */
		thumbUrlFor: function ( photo, i ) {
			if ( !photo || !photo.name ) {
				return '';
			}
			if ( !this.fallbackThumbs[ i ] ) {
				const direct = this.directThumbUrl( photo );
				if ( direct ) {
					return direct;
				}
			}
			return this.urls[ THUMB_WIDTH + '|' + photo.name ];
		},

		/**
		 * Send one cell to the API. It keeps its slot and its stall timer
		 * meanwhile, so the wait is bounded whatever happens to the request.
		 * A file the API cannot describe gives up the slot at once.
		 *
		 * @param {number} i Position in the flat photo list
		 */
		useApiThumb: function ( i ) {
			const photo = this.photos[ i ];
			const generation = this.generation;
			this.fallbackThumbs[ i ] = true;
			if ( !photo || !photo.name ) {
				this.markThumbLoaded( i );
				return;
			}
			this.resolveUrl( photo, THUMB_WIDTH ).then( function () {
				if ( generation !== this.generation ) {
					return;
				}
				if ( this.urls[ THUMB_WIDTH + '|' + photo.name ] ) {
					this.$nextTick( this.syncThumbs );
				} else {
					this.markThumbLoaded( i );
				}
			}.bind( this ) );
		},

		/**
		 * A thumbnail that would not load. The first miss on a derived URL is
		 * routine (see directThumbUrl), so it costs the cell one API request
		 * rather than a hole in the sheet. A second miss is a genuinely missing
		 * file and the cell gives up, keeping its slot free for the next one.
		 *
		 * @param {number} i Position in the flat photo list
		 */
		onThumbError: function ( i ) {
			if ( !this.fallbackThumbs[ i ] && !this.loadedThumbs[ i ] ) {
				this.useApiThumb( i );
				return;
			}
			this.markThumbLoaded( i );
		},

		/**
		 * Ask for the strip's photos, and warm the photo after next each way.
		 * The immediate neighbours are on the strip, so the browser fetches
		 * them as soon as their URLs arrive; the two behind them are what keeps
		 * the swipe after this one ready. Below four photos the strip already
		 * holds the whole set.
		 */
		preload: function () {
			const n = this.photos.length;
			if ( n === 0 ) {
				return;
			}
			const generation = this.generation;
			const width = this.width;
			const reach = n < 4 ? 1 : 2;
			for ( let d = -reach; d <= reach; d++ ) {
				const photo = this.photos[ ( ( this.index + d ) % n + n ) % n ];
				if ( !photo || !photo.name ) {
					continue;
				}
				const warm = Math.abs( d ) === 2;
				this.resolveUrl( photo, width ).then( function () {
					if ( generation !== this.generation ) {
						return;
					}
					const url = this.urls[ width + '|' + photo.name ];
					if ( warm && url ) {
						const img = new Image();
						img.src = url;
					}
					// A photo already in the browser's cache can finish
					// before its load handler is attached. See syncLoaded.
					this.$nextTick( this.syncLoaded );
				}.bind( this ) );
			}
		},

		onKeydown: function ( ev ) {
			switch ( ev.key ) {
				case 'Escape':
					ev.preventDefault();
					this.close();
					break;
				// In grid mode the arrows belong to the browser: the thumbnails
				// are real buttons, and hijacking arrows to step a photo that
				// is not on screen would be a nonsense.
				case 'ArrowRight':
					if ( this.isGrid ) { break; }
					ev.preventDefault();
					this.step( 1 );
					break;
				case 'ArrowLeft':
					if ( this.isGrid ) { break; }
					ev.preventDefault();
					this.step( -1 );
					break;
				// Quick way in and out of the contact sheet without reaching for
				// the toggle.
				case 'g':
				case 'G':
					if ( this.photos.length > 1 ) {
						ev.preventDefault();
						this.toggleGrid();
					}
					break;
				case 'Tab':
					this.trapTab( ev );
					break;
			}
		},

		/**
		 * Keep Tab inside the dialog. aria-modal alone hides the rest of the
		 * page from assistive tech but does nothing to focus order, so without
		 * this Tab walks out of the overlay into a page the reader cannot see.
		 *
		 * @param {KeyboardEvent} ev
		 */
		/**
		 * Switching between grid and photo unmounts the thumbnail that had
		 * focus, which drops focus to <body>: the arrow keys and Escape (bound
		 * on the root) then stop working. Put it back on the dialog.
		 */
		keepFocus: function () {
			const root = this.$refs.root;
			if ( root && !root.contains( document.activeElement ) ) {
				root.focus();
			}
		},

		trapTab: function ( ev ) {
			const root = this.$refs.root;
			if ( !root ) {
				return;
			}
			const focusable = root.querySelectorAll( 'a[href], button' );
			if ( focusable.length === 0 ) {
				return;
			}
			const first = focusable[ 0 ];
			const last  = focusable[ focusable.length - 1 ];

			if ( ev.shiftKey && ( document.activeElement === first || document.activeElement === root ) ) {
				ev.preventDefault();
				last.focus();
			} else if ( !ev.shiftKey && document.activeElement === last ) {
				ev.preventDefault();
				first.focus();
			}
		}
	}
} );
</script>
