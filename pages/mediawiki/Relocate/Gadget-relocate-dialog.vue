<template>
	<cdx-dialog
		class="rl-dialog"
		:open="isOpen"
		title="Relocate attraction"
		:subtitle="pageTitle"
		close-button-label="Close"
		:use-close-button="true"
		:primary-action="primaryAction"
		:default-action="defaultAction"
		@primary="onPrimary"
		@default="onDefault"
		@update:open="onToggle"
	>
		<p v-if="loading" class="rl-status">Reading the article…</p>

		<cdx-message v-else-if="fatal" type="error">
			{{ fatal }}
			<p><a :href="editUrl">Edit the page by hand</a> instead.</p>
		</cdx-message>

		<div v-else class="rl-form">
			<cdx-message v-if="buildError" type="error">{{ buildError }}</cdx-message>
			<!-- 1. The location being left. -->
			<section class="rl-step">
				<h3 class="rl-step__heading">Leaving {{ oldParkLabel }}</h3>
				<dl class="rl-moves">
					<template v-for="row in movingRows" :key="row.label">
						<dt>{{ row.label }}</dt>
						<dd>{{ row.value }}</dd>
					</template>
				</dl>
				<p class="rl-hint">These move into a new past location, above the {{ pastCount ? 'other ' + pastCount : 'infobox' }}.</p>
				<cdx-field class="rl-field">
					<template #label>Closed here</template>
					<template #description>The last season or date it operated at {{ oldParkLabel }}. Leave blank if you don't know.</template>
					<cdx-text-input v-model="closed" placeholder="e.g. October 2025"></cdx-text-input>
				</cdx-field>
			</section>

			<!-- 2. Where it is now. -->
			<section class="rl-step">
				<h3 class="rl-step__heading">Where is it now?</h3>
				<div class="t-segmented" role="group" aria-label="Where is it now">
					<button
						v-for="k in KINDS"
						:key="k.value"
						type="button"
						class="t-segmented__option"
						:aria-pressed="kind === k.value ? 'true' : 'false'"
						@click="setKind( k.value )"
					>{{ k.label }}</button>
				</div>

				<template v-if="kind">
					<cdx-field v-if="kind !== 'travelling'" class="rl-field">
						<template #label>{{ kind === 'storage' ? 'Stored at (optional)' : 'Park' }}</template>
						<div v-if="park" class="rl-selected">
							<span class="rl-selected__name">{{ park.page }}</span>
							<button type="button" class="rl-linkbtn" @click="clearPark">Change</button>
						</div>
						<!-- A park with no page yet. Not an error: the link is how the
						     page gets created, and the rest of this dialog works the
						     same. The choice below is for the case where it is a venue
						     rather than a park, which the travelling rule reads as
						     standalone only while it stays unlinked (DR-006 rule 5). -->
						<template v-if="park && park.isNew">
							<cdx-message type="notice" inline class="rl-newpark">
								No page for “{{ park.page }}” yet.
							</cdx-message>
							<cdx-checkbox v-model="parkLinked" :inline="true">
								Link to it, so it shows as a red link to create
							</cdx-checkbox>
						</template>
						<cdx-lookup
							v-else
							v-model:selected="lookupSel"
							:menu-items="parkItems"
							:menu-config="{ visibleItemLimit: 6 }"
							placeholder="Search for a park"
							@input="onParkInput"
							@update:selected="onParkSelect"
						>
							<template #no-results>No parks with a page here. Keep typing to use the name as it is.</template>
						</cdx-lookup>
					</cdx-field>

					<cdx-field class="rl-field">
						<template #label>{{ kind === 'travelling' ? 'Showman' : 'Owner (optional)' }}</template>
						<template #description>{{ ownerHint }}</template>
						<cdx-text-input v-model="owner" :placeholder="kind === 'travelling' ? 'e.g. John Smith' : ''"></cdx-text-input>
					</cdx-field>

					<div class="rl-pair">
						<cdx-field class="rl-field">
							<template #label>Location</template>
							<template #description>{{ locationHint }}</template>
							<cdx-text-input v-model="location"></cdx-text-input>
						</cdx-field>
						<cdx-field class="rl-field">
							<template #label>Country</template>
							<cdx-text-input v-model="country"></cdx-text-input>
						</cdx-field>
					</div>

					<div v-if="kind === 'park'" class="rl-pair">
						<cdx-field class="rl-field">
							<template #label>Latitude</template>
							<cdx-text-input v-model="lat" input-type="text" inputmode="decimal"></cdx-text-input>
						</cdx-field>
						<cdx-field class="rl-field">
							<template #label>Longitude</template>
							<cdx-text-input v-model="lon" input-type="text" inputmode="decimal"></cdx-text-input>
						</cdx-field>
					</div>

					<div class="rl-pair">
						<cdx-field class="rl-field">
							<template #label>{{ kind === 'storage' ? 'In storage since' : 'Opened here' }}</template>
							<template #description>Leave blank if you don't know.</template>
							<cdx-text-input v-model="opened" placeholder="e.g. April 2026"></cdx-text-input>
						</cdx-field>
						<cdx-field class="rl-field">
							<template #label>Status</template>
							<cdx-select v-model:selected="status" :menu-items="STATUSES"></cdx-select>
						</cdx-field>
					</div>

					<cdx-field class="rl-field">
						<template #label>Name</template>
						<template #description>Change this only if it was renamed for the move. The name it had at {{ oldParkLabel }} stays with that past location.</template>
						<cdx-text-input v-model="name"></cdx-text-input>
					</cdx-field>
				</template>
			</section>

			<!-- 3. The opening sentence, which a tool cannot safely rewrite alone. -->
			<section v-if="kind && leadOriginal" class="rl-step">
				<h3 class="rl-step__heading">Opening sentence</h3>
				<cdx-message v-if="leadMentionsOld && lead === leadOriginal" type="warning" inline>
					It still says the attraction is at {{ oldParkLabel }}.
				</cdx-message>
				<cdx-text-area v-model="lead" class="rl-lead" autosize></cdx-text-area>
				<div v-if="leadSuggestion && leadSuggestion !== lead" class="rl-suggest">
					<span class="rl-suggest__label">Suggested:</span>
					<button type="button" class="rl-linkbtn rl-suggest__text" @click="lead = leadSuggestion">{{ leadSuggestion }}</button>
				</div>
			</section>
		</div>
	</cdx-dialog>
</template>

<script>
// The relocation dialog: move the current stint into a new {{infobox past}}
// above the others, and point the main infobox at wherever it went.
//
// Everything is seeded from the article and written only through
// relocate-wikitext.js, which splices the params it owns and leaves every other
// byte alone. Nothing is saved from here: the rewritten text is handed to the
// source editor with "Show changes" open, so the diff is reviewed there and the
// editor can add a reference before saving the ordinary way.
const { defineComponent, ref, computed } = require( 'vue' );
const { CdxDialog, CdxField, CdxTextInput, CdxTextArea, CdxLookup, CdxSelect, CdxMessage, CdxCheckbox } = require( '@wikimedia/codex' );
const wt = require( './relocate-wikitext.js' );

const api = new mw.Api();

const KINDS = [
	{ value: 'park', label: 'At another park' },
	{ value: 'travelling', label: 'Travelling' },
	{ value: 'storage', label: 'In storage' }
];

// The live half of Module:Status's vocabulary, plus storage and unknown —
// the states a relocated attraction can be in.
const STATUSES = [
	'operating', 'under construction', 'standing but not operating', 'in storage', 'unknown'
].map( function ( s ) {
	return { value: s, label: s.charAt( 0 ).toUpperCase() + s.slice( 1 ) };
} );

// Marker for the lookup's "use what I typed" item. A menu value has to be a
// string, and this one cannot collide with a page title.
const NEW_PARK = '\u0000new:';

// A park name typed by hand becomes a link target, so the characters that would
// break the link (or the param) come out first.
function cleanTitle( value ) {
	return String( value || '' ).replace( /[\[\]|{}<>#]/g, '' ).replace( /\s+/g, ' ' ).trim();
}

function escapeSql( value ) {
	return String( value == null ? '' : value ).replace( /\\/g, '\\\\' ).replace( /'/g, "\\'" );
}

// "[[Adventure Island (UK)|Adventure Island]]" → "Adventure Island"
function plain( value ) {
	return String( value || '' )
		.replace( /\[\[([^\]|]*)\|([^\]]*)\]\]/g, '$2' )
		.replace( /\[\[([^\]]*)\]\]/g, '$1' )
		.replace( /'{2,}/g, '' )
		.trim();
}

function coordText( v ) {
	const n = parseFloat( v );
	return isNaN( n ) ? '' : String( Number( n.toFixed( 6 ) ) );
}

module.exports = exports = defineComponent( {
	name: 'RelocateDialog',
	components: { CdxDialog, CdxField, CdxTextInput, CdxTextArea, CdxLookup, CdxSelect, CdxMessage, CdxCheckbox },

	setup() {
		const isOpen    = ref( false );
		const loading   = ref( false );
		const fatal     = ref( '' );
		const leaving    = ref( false );
		const buildError = ref( '' );

		const pageTitle = ref( '' );
		const page      = ref( null ); // { title, text, baseTimestamp, startTimestamp }
		const state     = ref( null ); // wt.read() of page.text

		const closed   = ref( '' );
		const kind     = ref( '' );
		const park     = ref( null ); // { page, name, isNew }
		const parkLinked = ref( true );
		const owner    = ref( '' );
		const location = ref( '' );
		const country  = ref( '' );
		const lat      = ref( '' );
		const lon      = ref( '' );
		const opened   = ref( '' );
		const status   = ref( 'operating' );
		const name     = ref( '' );
		const lead     = ref( '' );
		const leadOriginal = ref( '' );

		const lookupSel = ref( null );
		const parkItems = ref( [] );
		let parkRows = {};

		const editUrl = computed( function () {
			return mw.util.getUrl( pageTitle.value, { action: 'edit' } );
		} );

		const oldParkLabel = computed( function () {
			const s = state.value && state.value.stint;
			if ( !s ) { return ''; }
			return plain( s.park ) || plain( s.owner ) || plain( s.location ) || 'its current location';
		} );
		const pastCount = computed( function () {
			return state.value ? state.value.pasts.length : 0;
		} );

		// What the new past block will carry, in words. Only the filled ones —
		// an empty row here reads as "this will be lost".
		const movingRows = computed( function () {
			const s = state.value;
			if ( !s ) { return []; }
			const rows = [
				[ 'Name', s.name ],
				[ 'Park', plain( s.stint.park ) ],
				[ 'Owner', plain( s.stint.owner ) ],
				[ 'Location', plain( s.stint.location ) ],
				[ 'Country', s.stint.country ],
				[ 'Coordinates', s.stint.coord_lat && s.stint.coord_long ?
					s.stint.coord_lat + ', ' + s.stint.coord_long : '' ],
				[ 'Section', plain( s.stint.section ) ],
				[ 'Opened', plain( s.stint.opened ) ],
				[ 'Cost', plain( s.stint.cost ) ],
				[ 'Replaced', plain( s.stint.replaced ) ],
				[ 'Replacement', plain( s.stint.replacement ) ]
			];
			return rows.filter( function ( r ) { return r[ 1 ]; } )
				.map( function ( r ) { return { label: r[ 0 ], value: r[ 1 ] }; } );
		} );

		const ownerHint = computed( function () {
			if ( kind.value === 'travelling' ) { return 'Who tours it now.'; }
			if ( kind.value === 'storage' ) { return 'Who owns it while it is stored.'; }
			return 'Only if it is on loan to the park from someone else.';
		} );
		const locationHint = computed( function () {
			if ( kind.value === 'travelling' ) { return 'Starts with “Travelling”, which is what marks it as touring.'; }
			if ( kind.value === 'storage' ) { return 'Starts with “In storage”. A place can follow a comma.'; }
			return 'Town and region, without the country.';
		} );

		const nextPark = computed( function () {
			if ( !park.value ) { return ''; }
			// An unlinked park is plain text, which the travelling rule reads as a
			// venue rather than a park. Only ever the editor's own choice.
			return parkLinked.value ? wt.parkLink( park.value ) : wt.escapeValue( park.value.name );
		} );

		const leadMentionsOld = computed( function () {
			const s = state.value;
			if ( !s || !leadOriginal.value ) { return false; }
			const needles = [ s.stint.park, plain( s.stint.park ) ].filter( Boolean );
			return needles.some( function ( n ) { return leadOriginal.value.indexOf( n ) !== -1; } );
		} );

		// Offered for the one shape common enough to be worth it; never applied.
		const leadSuggestion = computed( function () {
			const s = state.value;
			if ( !s || !leadMentionsOld.value ) { return null; }
			let phrase;
			if ( kind.value === 'park' && park.value ) {
				phrase = 'currently located at ' + nextPark.value +
					( location.value ? ' in ' + location.value.trim() + ( country.value ? ', ' + country.value.trim() : '' ) : '' );
			} else if ( kind.value === 'travelling' && owner.value.trim() ) {
				phrase = 'currently owned by travelling showman ' + owner.value.trim();
			} else if ( kind.value === 'storage' ) {
				phrase = 'currently in storage' + ( park.value ? ' at ' + nextPark.value : '' );
			} else {
				return null;
			}
			return wt.suggestLead( leadOriginal.value, s.stint.park, phrase );
		} );

		const formComplete = computed( function () {
			if ( !kind.value ) { return false; }
			if ( kind.value === 'park' ) { return !!park.value; }
			if ( kind.value === 'travelling' ) { return !!owner.value.trim(); }
			return true;
		} );

		const primaryAction = computed( function () {
			return {
				label: leaving.value ? 'Opening the editor…' : 'Continue in editor',
				actionType: 'progressive',
				disabled: leaving.value || loading.value || !!fatal.value || !formComplete.value
			};
		} );
		const defaultAction = computed( function () {
			return { label: 'Cancel', disabled: leaving.value };
		} );

		function reset() {
			fatal.value = ''; leaving.value = false; buildError.value = '';
			page.value = null; state.value = null;
			closed.value = ''; kind.value = ''; park.value = null; parkLinked.value = true; owner.value = '';
			location.value = ''; country.value = ''; lat.value = ''; lon.value = '';
			opened.value = ''; status.value = 'operating'; name.value = '';
			lead.value = ''; leadOriginal.value = '';
			lookupSel.value = null; parkItems.value = []; parkRows = {};
		}

		function open( payload ) {
			reset();
			const title = ( payload && payload.title ) || mw.config.get( 'wgPageName' );
			pageTitle.value = title.replace( /_/g, ' ' );
			isOpen.value = true;
			loading.value = true;
			api.get( {
				action: 'query', prop: 'revisions', titles: title, rvprop: 'content|timestamp',
				rvslots: 'main', curtimestamp: true, formatversion: 2
			} ).then( function ( res ) {
				const pg = res.query.pages[ 0 ];
				if ( pg.missing ) { fatal.value = 'This page doesn’t exist.'; return; }
				const rev = pg.revisions[ 0 ];
				const text = rev.slots.main.content;
				const read = wt.read( text );
				if ( read.error ) {
					fatal.value = {
						multitrack: 'This article has several tracks in one infobox, and this tool can’t tell which of them moved. Relocate it by hand.',
						noinfobox: 'There is no ride, roller coaster or water slide infobox on this page.',
						several: 'This page has more than one attraction infobox, so it is not clear which one moved.'
					}[ read.error ];
					return;
				}
				page.value = { title: pg.title, text: text, baseTimestamp: rev.timestamp, startTimestamp: res.curtimestamp };
				pageTitle.value = pg.title;
				state.value = read;
				closed.value = plain( read.stint.closed ) ? read.stint.closed : '';
				name.value = read.name;
				country.value = read.stint.country;
				const found = wt.findLead( text );
				leadOriginal.value = found ? found.text : '';
				lead.value = leadOriginal.value;
			} ).catch( function () {
				fatal.value = 'Couldn’t read the article.';
			} ).then( function () {
				loading.value = false;
			} );
		}

		function setKind( value ) {
			if ( kind.value === value ) { return; }
			kind.value = value;
			const s = state.value.stint;
			// Each kind has its own marker in Location (DR-006): a travel or
			// storage prefix is what Module:Travelling reads.
			if ( value === 'travelling' ) {
				park.value = null;
				location.value = 'Travelling';
				lat.value = ''; lon.value = '';
				status.value = 'operating';
			} else if ( value === 'storage' ) {
				location.value = 'In storage';
				lat.value = ''; lon.value = '';
				status.value = 'in storage';
			} else {
				location.value = park.value ? location.value : '';
				status.value = 'operating';
			}
			if ( !country.value ) { country.value = s.country; }
		}

		// ── Park search, straight from Amusement_Parks ─────────────────────
		let searchSeq = 0;
		let resolveSeq = 0;
		let searchTimer = null;
		function onParkInput( value ) {
			const q = String( value || '' ).trim();
			clearTimeout( searchTimer );
			if ( q.length < 2 ) { parkItems.value = []; return; }
			searchTimer = setTimeout( function () { searchParks( q ); }, 200 );
		}
		function searchParks( q ) {
			const mine = ++searchSeq;
			const like = escapeSql( q ).replace( /[%_]/g, '\\$&' );
			api.get( {
				action: 'cargoquery',
				tables: 'Amusement_Parks',
				fields: 'Amusement_Parks._pageName=Page,Name,Location,Country,State,Coordinates__lat=Lat,Coordinates__lon=Lon,Status',
				where: "Amusement_Parks._pageName LIKE '" + like + "%' OR Name LIKE '" + like + "%' OR Amusement_Parks._pageName LIKE '% " + like + "%'",
				orderBy: 'Amusement_Parks._pageName',
				limit: 20,
				format: 'json'
			} ).catch( function () {
				return {};
			} ).then( function ( res ) {
				if ( mine !== searchSeq ) { return; }
				parkRows = {};
				const items = ( res.cargoquery || [] ).map( function ( r ) {
					const row = r.title;
					parkRows[ row.Page ] = row;
					return {
						value: row.Page,
						label: row.Page,
						description: [ row.Location, row.Country ].filter( Boolean ).join( ', ' ) +
							( row.Status && row.Status.toLowerCase() !== 'operating' ? ' · ' + row.Status : '' )
					};
				} );
				// A park the wiki has never heard of is the ordinary case for a
				// relocation — rides move to places that have no article yet, and
				// without this the dialog simply refuses to continue. The name is
				// offered as typed, and checked against the wiki on selection.
				const typed = cleanTitle( q );
				if ( typed && !parkRows[ typed ] ) {
					items.push( {
						value: NEW_PARK + typed,
						label: 'Use “' + typed + '”',
						description: 'A park with no page here yet'
					} );
				}
				parkItems.value = items;
			} );
		}

		/**
		 * Fill the location fields from a park's Cargo row.
		 * Never overwrites with a blank: a park row with no coordinates must not
		 * wipe what the editor has already typed.
		 */
		function fillFromPark( row ) {
			if ( kind.value === 'park' ) {
				if ( row.Location ) { location.value = row.Location; }
				if ( coordText( row.Lat ) ) { lat.value = coordText( row.Lat ); }
				if ( coordText( row.Lon ) ) { lon.value = coordText( row.Lon ); }
			}
			country.value = row.Country || country.value;
		}

		function onParkSelect( value ) {
			if ( !value ) { return; }
			if ( parkRows[ value ] ) {
				park.value = { page: value, name: parkRows[ value ].Name || value };
				parkLinked.value = true;
				fillFromPark( parkRows[ value ] );
				return;
			}
			if ( value.indexOf( NEW_PARK ) !== 0 ) { return; }

			const typed = value.slice( NEW_PARK.length );
			park.value = { page: typed, name: typed, isNew: true };
			parkLinked.value = true;

			// The search only sees parks with a Cargo row, so a typed name may well
			// be a page already — one without the park infobox, or a redirect to the
			// park's real title. Resolve it, so the article doesn't end up linking a
			// red link beside an existing page, and pick up its details if it has any.
			const mine = ++resolveSeq;
			api.get( {
				action: 'query', titles: typed, prop: 'info', redirects: 1, formatversion: 2
			} ).then( function ( res ) {
				if ( mine !== resolveSeq || !park.value || park.value.page !== typed ) { return; }
				const pg = ( res.query && res.query.pages && res.query.pages[ 0 ] ) || {};
				if ( pg.missing ) { return; }
				// A redirect resolves to its target, which is the title to link.
				const title = pg.title || typed;
				park.value = { page: title, name: typed === title ? title : typed };
				return cargoRowFor( title ).then( function ( row ) {
					if ( mine === resolveSeq && row ) {
						parkRows[ title ] = row;
						park.value = { page: title, name: row.Name || title };
						fillFromPark( row );
					}
				} );
			} ).catch( function () {} );
		}

		// One park's row by exact title, for a name typed rather than picked.
		function cargoRowFor( title ) {
			return api.get( {
				action: 'cargoquery',
				tables: 'Amusement_Parks',
				fields: 'Amusement_Parks._pageName=Page,Name,Location,Country,State,Coordinates__lat=Lat,Coordinates__lon=Lon,Status',
				where: "Amusement_Parks._pageName = '" + escapeSql( title ) + "'",
				limit: 1,
				format: 'json'
			} ).then( function ( res ) {
				const first = ( res.cargoquery || [] )[ 0 ];
				return first ? first.title : null;
			} ).catch( function () { return null; } );
		}

		function clearPark() {
			park.value = null;
			parkLinked.value = true;
			lookupSel.value = null;
			parkItems.value = [];
		}

		// ── Build, then hand over to the editor ────────────────────────────
		function build() {
			const esc = wt.escapeValue;
			const s = state.value;
			return wt.apply( page.value.text, {
				closed: esc( closed.value ),
				stint: s.stint,
				name: name.value.trim() || s.name,
				status: status.value,
				next: {
					park: nextPark.value,
					owner: esc( owner.value ),
					location: esc( location.value ),
					country: esc( country.value ),
					// The new place's state, if it has one — a park row carries it,
					// anything else is left for the editor.
					state: park.value && parkRows[ park.value.page ] ? esc( parkRows[ park.value.page ].State || '' ) : '',
					coord_lat: kind.value === 'park' ? coordText( lat.value ) : '',
					coord_long: kind.value === 'park' ? coordText( lon.value ) : '',
					opened: esc( opened.value )
				},
				lead: lead.value !== leadOriginal.value ? lead.value : undefined
			} );
		}

		function summary() {
			const from = oldParkLabel.value;
			let to;
			if ( kind.value === 'park' ) { to = park.value.page; }
			else if ( kind.value === 'travelling' ) { to = 'travelling (' + owner.value.trim() + ')'; }
			else { to = 'storage' + ( park.value ? ' at ' + park.value.page : '' ); }
			return 'Relocated: ' + from + ' → ' + to;
		}

		// "2026-06-27T16:58:20Z" → "20260627165820", the form EditPage's
		// wpEdittime/wpStarttime take.
		function mwTimestamp( iso ) {
			return String( iso || '' ).replace( /[^0-9]/g, '' ).slice( 0, 14 );
		}

		/**
		 * Open the source editor on the rewritten text, with "Show changes" open.
		 *
		 * This is the same POST the edit form makes when you press Show changes,
		 * so the editor arrives with the diff on top, the text below, and the
		 * summary filled in, and nothing is saved until the editor saves it. The
		 * two timestamps are the revision the dialog read, so an edit made in the
		 * meantime still comes back as an ordinary edit conflict.
		 */
		function continueInEditor() {
			if ( leaving.value ) { return; }
			const result = build();
			if ( result.error ) {
				buildError.value = 'Couldn’t build the edit (' + result.error + '). Edit the page by hand instead.';
				return;
			}
			buildError.value = '';
			leaving.value = true;

			const token = mw.user.tokens.get( 'csrfToken' );
			const tokenReady = token && token !== '+\\' ?
				Promise.resolve( token ) :
				api.getToken( 'csrf' );
			tokenReady.then( function ( editToken ) {
				const fields = {
					wpTextbox1: result.text,
					wpSummary: summary(),
					wpEditToken: editToken,
					wpEdittime: mwTimestamp( page.value.baseTimestamp ),
					wpStarttime: mwTimestamp( page.value.startTimestamp ),
					wpSection: '',
					model: 'wikitext',
					format: 'text/x-wiki',
					wpDiff: 'Show changes',
					// EditPage reads a POST without this as truncated and refuses it.
					wpUltimateParam: '1'
				};
				const form = document.createElement( 'form' );
				form.method = 'post';
				form.action = mw.util.getUrl( page.value.title, { action: 'submit' } );
				form.style.display = 'none';
				Object.keys( fields ).forEach( function ( k ) {
					const input = document.createElement( k === 'wpTextbox1' ? 'textarea' : 'input' );
					input.name = k;
					input.value = fields[ k ];
					form.appendChild( input );
				} );
				document.body.appendChild( form );
				form.submit();
			} ).catch( function () {
				leaving.value = false;
				buildError.value = 'Couldn’t open the editor. Check you are still logged in and try again.';
			} );
		}

		function onPrimary() {
			continueInEditor();
		}
		function onDefault() {
			close();
		}
		function close() {
			if ( leaving.value ) { return; }
			if ( kind.value && !window.confirm( 'Discard this relocation?' ) ) { return; }
			isOpen.value = false;
		}
		function onToggle( value ) {
			if ( !value ) { close(); }
		}

		return {
			KINDS, STATUSES,
			isOpen, loading, fatal, leaving, buildError, pageTitle, editUrl,
			oldParkLabel, pastCount, movingRows,
			closed, kind, park, parkLinked, owner, location, country, lat, lon, opened, status, name,
			ownerHint, locationHint, lead, leadOriginal, leadMentionsOld, leadSuggestion,
			lookupSel, parkItems,
			primaryAction, defaultAction,
			open, setKind, onParkInput, onParkSelect, clearPark, onPrimary, onDefault, onToggle
		};
	}
} );
</script>
