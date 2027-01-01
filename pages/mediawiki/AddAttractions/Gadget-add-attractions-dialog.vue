<template>
	<cdx-dialog
		class="aa-dialog"
		:open="isOpen"
		title="Add water slides"
		:subtitle="park ? park.name : ''"
		close-button-label="Close"
		:use-close-button="true"
		:primary-action="primaryAction"
		:default-action="defaultAction"
		@primary="onPrimary"
		@default="onDefault"
		@update:open="onToggle"
	>
		<cdx-message v-if="fatal" type="error" class="aa-message">{{ fatal }}</cdx-message>
		<template v-else>
			<cdx-message v-if="moved.length" type="notice" :inline="true" class="aa-message">
				Left out {{ moved.join( ', ' ) }}: the table says {{ moved.length === 1 ? 'it' : 'they' }} moved to
				another park, so {{ moved.length === 1 ? 'its page belongs' : 'their pages belong' }} there.
			</cdx-message>
			<cdx-message v-if="parkTableText" type="notice" :inline="true" class="aa-message">
				{{ parkTableText }}
			</cdx-message>
			<cdx-message v-if="restored" type="notice" :inline="true" class="aa-message">
				Restored the slides you hadn’t created yet.
			</cdx-message>
			<cdx-message v-if="finished" :type="failures ? 'warning' : 'success'" class="aa-message">
				{{ finishedText }}
			</cdx-message>

			<div class="aa-layout">
				<div class="aa-list-col">
					<p v-if="loading" class="aa-status">Reading {{ payloadPage }}…</p>
					<ol v-else class="aa-list" :aria-busy="busy ? 'true' : 'false'">
						<li
							v-for="row in rows"
							:key="row.id"
							class="aa-row"
							:class="{ 'aa-row--open': row.id === selectedId }"
						>
							<button
								type="button"
								class="aa-row__summary"
								:aria-expanded="row.id === selectedId ? 'true' : 'false'"
								@click="select( row.id )"
							>
								<span class="aa-row__name">{{ row.name || 'New water slide' }}</span>
								<span class="aa-row__facts">{{ facts( row ) }}</span>
								<span class="aa-row__state" :class="'aa-row__state--' + rowState( row ).tone">
									{{ rowState( row ).text }}
								</span>
							</button>

							<div v-if="row.id === selectedId && !row.done" class="aa-row__body">
								<label class="aa-field">
									<span class="aa-field__label">Name</span>
									<cdx-text-input
										:ref="nameRef"
										v-model="row.name"
										:disabled="busy"
										placeholder="As the park signs it"
										@keydown.enter.prevent="addRow"
									></cdx-text-input>
								</label>
								<cdx-checkbox v-model="row.placeholder" :disabled="busy" class="aa-placeholder">
									Placeholder name
									<template #description>The real name isn’t known, so the page says its title is a placeholder.</template>
								</cdx-checkbox>

								<!-- What became of it. A slide from a former / standing / stored
									table, or from a closed park, picks among those; a new
									slide can also be operating. A table row under an
									operating heading has nothing to pick. -->
								<div v-if="statusesFor( row ).length" class="aa-field">
									<span :id="'aa-status-' + row.id" class="aa-field__label">Status</span>
									<div class="t-segmented aa-segmented" role="group" :aria-labelledby="'aa-status-' + row.id">
										<button
											v-for="st in statusesFor( row )"
											:key="st.value"
											type="button"
											class="t-segmented__option"
											:disabled="busy"
											:aria-pressed="row.status === st.value ? 'true' : 'false'"
											@click="row.status = st.value"
										>{{ st.label }}</button>
									</div>
									<span v-if="statusProblem( row )" class="aa-problem">{{ statusProblem( row ) }}</span>
								</div>
								<div v-if="row.status !== 'operating'" class="aa-pair aa-pair--date-first">
									<label class="aa-field aa-field--narrow">
										<span class="aa-field__label">Closed</span>
										<cdx-text-input v-model="row.closed" :disabled="busy" placeholder="2009"></cdx-text-input>
									</label>
									<label class="aa-field">
										<span class="aa-field__label">Fate</span>
										<cdx-text-input v-model="row.fate" :disabled="busy" placeholder="Demolished"></cdx-text-input>
									</label>
								</div>

								<div class="aa-title">
									<template v-if="row.editTitle">
										<label class="aa-field">
											<span class="aa-field__label">Page title</span>
											<cdx-text-input v-model="row.title" :disabled="busy"></cdx-text-input>
										</label>
										<span v-if="row.fromTable && retitled( row )" class="aa-hint">
											The park’s links to {{ row.tableTitle }} will point here instead.
										</span>
									</template>
									<template v-else>
										<span class="aa-field__label">Page</span>
										<span class="aa-title__text">{{ titleOf( row ) || '—' }}</span>
										<button type="button" class="aa-link" :disabled="busy" @click="editTitle( row )">Change</button>
										<span v-if="row.fromTable" class="aa-hint">The park’s table links here.</span>
									</template>
									<span v-if="titleProblem( row )" class="aa-problem">{{ titleProblem( row ) }}</span>
								</div>

								<div v-for="g in SEGMENTS" :key="g.field" class="aa-field">
									<span :id="'aa-' + g.field + '-' + row.id" class="aa-field__label">{{ g.label }}</span>
									<div class="t-segmented aa-segmented" role="group" :aria-labelledby="'aa-' + g.field + '-' + row.id">
										<button
											v-for="v in vocab[ g.field ]"
											:key="v"
											type="button"
											class="t-segmented__option"
											:disabled="busy"
											:aria-pressed="row[ g.field ] === v ? 'true' : 'false'"
											@click="toggle( row, g.field, v )"
										>{{ v }}</button>
									</div>
								</div>

								<div class="aa-pair">
									<div class="aa-types">
										<div v-for="( t, i ) in row.types" :key="i" class="aa-type">
											<label class="aa-field">
												<span class="aa-field__label">{{ i === 0 ? 'Type' : 'Type ' + ( i + 1 ) }}</span>
												<cdx-select
													v-model:selected="row.types[ i ]"
													:menu-items="typeItemsFor( row, i )"
													:disabled="busy"
													default-label="No type"
												></cdx-select>
											</label>
											<button
												v-if="i > 0"
												type="button"
												class="aa-link aa-type__remove"
												:disabled="busy"
												@click="row.types.splice( i, 1 )"
											>Remove</button>
										</div>
										<button
											v-if="row.types[ row.types.length - 1 ] && row.types.length < MAX_TYPES"
											type="button"
											class="aa-link aa-type__add"
											:disabled="busy"
											@click="row.types.push( '' )"
										>Add another type</button>
									</div>
									<label class="aa-field aa-field--narrow">
										<span class="aa-field__label">Lanes</span>
										<cdx-text-input
											v-model="row.lanes"
											input-type="number"
											min="1"
											:disabled="busy"
											placeholder="1"
										></cdx-text-input>
									</label>
								</div>

								<!-- Everything optional, behind one line that says what is set.
									Open or shut stays the same from slide to slide. -->
								<details class="aa-more" :open="moreOpen" @toggle="onMoreToggle">
									<summary class="aa-more__summary">
										<span class="aa-more__label">More details</span>
										<span class="aa-more__facts">{{ moreFacts( row ) }}</span>
									</summary>
									<div class="aa-more__body">
										<div class="aa-pair">
											<label class="aa-field">
												<span class="aa-field__label">Section</span>
												<cdx-lookup
													v-model:selected="row.sectionPick"
													v-model:input-value="row.section"
													:menu-items="suggest( sections, row.section )"
													:menu-config="{ visibleItemLimit: 6 }"
													:disabled="busy"
													placeholder="Area of the park"
												></cdx-lookup>
											</label>
											<label class="aa-field aa-field--narrow">
												<span class="aa-field__label">Opened</span>
												<cdx-text-input v-model="row.opened" :disabled="busy" placeholder="2015"></cdx-text-input>
											</label>
										</div>

										<label class="aa-field">
											<span class="aa-field__label">Manufacturer</span>
											<cdx-lookup
												v-model:selected="row.manufacturerPick"
												v-model:input-value="row.manufacturer"
												:menu-items="suggest( makers, row.manufacturer )"
												:menu-config="{ visibleItemLimit: 6 }"
												:disabled="busy"
											></cdx-lookup>
										</label>

										<div v-for="( line, i ) in row.products" :key="i" class="aa-product">
											<label class="aa-field">
												<span class="aa-field__label">{{ i === 0 ? 'Product' : 'Product ' + ( i + 1 ) }}</span>
												<cdx-lookup
													v-model:selected="line.page"
													v-model:input-value="line.input"
													:menu-items="productItems( row, line )"
													:menu-config="{ visibleItemLimit: 6 }"
													:disabled="busy"
													placeholder="Search water slide products"
													@update:selected="pickProduct( row, line )"
												>
													<template #no-results>No water slide product by that name.</template>
												</cdx-lookup>
											</label>
											<label v-if="variantItems( line ).length > 1" class="aa-field aa-field--narrow">
												<span class="aa-field__label">Variant</span>
												<cdx-select
													v-model:selected="line.variant"
													:menu-items="variantItems( line )"
													:disabled="busy"
													default-label="Not known"
												></cdx-select>
											</label>
											<button type="button" class="aa-link aa-product__remove" :disabled="busy" @click="row.products.splice( i, 1 )">Remove</button>
										</div>
										<button type="button" class="aa-link aa-product__add" :disabled="busy" @click="addProduct( row )">
											{{ row.products.length ? 'Add another product' : 'Add a product' }}
										</button>

										<div class="aa-facts">
											<label v-for="f in aw.FACTS" :key="f.key" class="aa-field aa-field--narrow">
												<span class="aa-field__label">{{ f.label }}{{ unitOf( f ) ? ' (' + unitOf( f ) + ')' : '' }}</span>
												<cdx-text-input v-model="row[ f.key ]" input-type="number" min="0" :disabled="busy"></cdx-text-input>
											</label>
										</div>

										<fieldset v-for="slot in sourceSlots( row )" :key="slot.key" class="aa-source">
											<legend class="aa-field__label">{{ slot.legend }}</legend>
											<cdx-select
												v-if="knownSources( row, slot.key ).length"
												:selected="null"
												:menu-items="knownSources( row, slot.key )"
												:disabled="busy"
												default-label="Use a source already cited"
												class="aa-source__pick"
												@update:selected="fillSource( row, slot.key, $event )"
											></cdx-select>
											<label class="aa-field">
												<span class="aa-field__label">Address</span>
												<cdx-text-input v-model="row[ slot.key ].url" input-type="url" :disabled="busy" placeholder="https://"></cdx-text-input>
											</label>
											<span v-if="archiveNote( row[ slot.key ] )" class="aa-hint">{{ archiveNote( row[ slot.key ] ) }}</span>
											<div class="aa-pair aa-pair--even">
												<label class="aa-field">
													<span class="aa-field__label">Title</span>
													<cdx-text-input v-model="row[ slot.key ].title" :disabled="busy"></cdx-text-input>
												</label>
												<label class="aa-field">
													<span class="aa-field__label">Title in English</span>
													<cdx-text-input v-model="row[ slot.key ].transTitle" :disabled="busy" placeholder="If it isn’t in English"></cdx-text-input>
												</label>
											</div>
											<div class="aa-pair aa-pair--three">
												<label class="aa-field">
													<span class="aa-field__label">Website</span>
													<cdx-text-input v-model="row[ slot.key ].website" :disabled="busy" :placeholder="hostOf( row[ slot.key ].url )"></cdx-text-input>
												</label>
												<label class="aa-field aa-field--narrow">
													<span class="aa-field__label">Language</span>
													<cdx-text-input v-model="row[ slot.key ].language" :disabled="busy" placeholder="ru"></cdx-text-input>
												</label>
												<label class="aa-field aa-field--narrow">
													<span class="aa-field__label">Published</span>
													<cdx-text-input v-model="row[ slot.key ].date" :disabled="busy" placeholder="2023-03-12"></cdx-text-input>
												</label>
											</div>
											<span class="aa-hint">{{ slot.hint }}</span>
										</fieldset>
										<span v-if="detailProblem( row )" class="aa-problem">{{ detailProblem( row ) }}</span>
									</div>
								</details>

								<!-- Hand what this slide has to others: a park's slides share
									a fate, a section or a source in runs. Fields first, then
									which slides, so the follow-up sits below its answer. -->
								<details v-if="copyFieldsFor( row ).length && copyCandidates( row ).length" class="aa-copy">
									<summary class="aa-copy__summary">Copy to other slides</summary>
									<div class="aa-copy__body">
										<div class="aa-copy__fields">
											<cdx-checkbox
												v-for="c in copyFieldsFor( row )"
												:key="c.key"
												v-model="copyFields"
												:input-value="c.key"
												:disabled="busy"
												:inline="true"
											>{{ c.label }}</cdx-checkbox>
										</div>
										<div class="aa-copy__quick">
											<button type="button" class="aa-link" :disabled="busy" @click="pickTargets( row, 'all' )">
												All {{ copyCandidates( row ).length }}
											</button>
											<button
												v-if="copyGroup( row ).ids.length"
												type="button"
												class="aa-link"
												:disabled="busy"
												@click="pickTargets( row, 'group' )"
											>The {{ copyGroup( row ).ids.length }} named “{{ copyGroup( row ).word }} …”</button>
											<button type="button" class="aa-link" :disabled="busy" @click="pickTargets( row, 'none' )">None</button>
										</div>
										<ul class="aa-copy__targets">
											<li v-for="r in copyCandidates( row )" :key="r.id">
												<cdx-checkbox v-model="copyIds" :input-value="r.id" :disabled="busy">{{ r.name || 'New water slide' }}</cdx-checkbox>
											</li>
										</ul>
										<cdx-button :disabled="busy || !copyFields.length || !copyIds.length" @click="copyTo( row )">
											Copy to {{ copyIds.length }} slide{{ copyIds.length === 1 ? '' : 's' }}
										</cdx-button>
										<span v-if="copied" class="aa-hint" aria-live="polite">{{ copied }}</span>
									</div>
								</details>

								<p class="aa-place">
									<template v-if="row.lat != null">
										<span class="aa-coords">{{ coordText( row ) }}</span>
										<button type="button" class="aa-link" :disabled="busy" @click="unplace( row )">Clear</button>
									</template>
									<span v-else class="aa-hint">Not placed. Click the map where riders set off.</span>
								</p>

								<cdx-button
									v-if="!row.fromTable"
									weight="quiet"
									action="destructive"
									class="aa-remove"
									:disabled="busy"
									@click="removeRow( row )"
								>Remove</cdx-button>
							</div>
							<p v-else-if="row.id === selectedId && row.done" class="aa-row__body aa-done">
								<a :href="pageUrl( row.title )" target="_blank" rel="noopener">{{ row.title }}</a>
							</p>
							<p v-if="row.error" class="aa-problem aa-row__error">{{ row.error }}</p>
						</li>
					</ol>
					<cdx-button v-if="!loading && !finished" class="aa-add" :disabled="busy" @click="addRow">
						Add a water slide
					</cdx-button>
				</div>

				<div class="aa-map-col">
					<!-- The placing class sits on the stage: Leaflet owns the map
						element's own classes, and a binding there would wipe them. -->
					<div class="cpk-stage aa-stage" :class="{ 'aa-stage--placing': canPlace }">
						<div ref="mapEl" class="cpk-map aa-map"></div>
						<div class="t-segmented t-segmented--on-image cpk-basemap" role="group" aria-label="Basemap">
							<button
								v-for="b in BASEMAPS"
								:key="b.value"
								type="button"
								class="t-segmented__option"
								:aria-pressed="basemap === b.value ? 'true' : 'false'"
								@click="setBasemap( b.value )"
							>{{ b.label }}</button>
						</div>
					</div>
					<div
						v-if="basemap === 'historic'"
						class="cpk-history"
						:class="{ 'cpk-history--busy': historyBusy, 'cpk-history--dim': historyDim }"
						:aria-busy="historyBusy ? 'true' : null"
					>
						<span v-if="historyState === 'none'" class="cpk-history__note">
							The archive has nothing here older than the satellite view.
						</span>
						<span v-else-if="historyState === 'error'" class="cpk-history__note">
							The imagery archive couldn’t be reached. Try again later.
						</span>
						<template v-else>
							<span class="cpk-history__label">Imagery from</span>
							<cdx-select
								v-model:selected="releaseValue"
								:menu-items="historyItems"
								:disabled="historyState !== 'ready'"
								default-label="Loading…"
								class="cpk-history__select"
							></cdx-select>
							<cdx-button weight="quiet" :disabled="!canStep( 1 )" @click="step( 1 )">Older</cdx-button>
							<cdx-button weight="quiet" :disabled="!canStep( -1 )" @click="step( -1 )">Newer</cdx-button>
						</template>
					</div>
					<p class="aa-readout" aria-live="polite">{{ mapHint }}</p>
				</div>
			</div>
		</template>
	</cdx-dialog>
</template>

<script>
// One park, many new water slides, one Create.
//
// Each row is a slide: its name, the few fields that differ from slide to
// slide, and a pin. Everything the park already says (park, location,
// country) comes from its infobox and is never asked. Create writes each
// article, adds the rows to the park's table, then purges the park and every
// attraction at it, so the navplates on the pages made earlier list the new
// ones without a manual purge.
//
// Red links already in the park's water slide table come in as rows, their
// titles fixed to what the table links to. Rows not yet created are kept in
// localStorage per park, so closing the dialog by accident loses nothing.
const { defineComponent, ref, computed, watch, nextTick } = require( 'vue' );
const { CdxDialog, CdxMessage, CdxButton, CdxTextInput, CdxSelect, CdxCheckbox, CdxLookup } = require( '@wikimedia/codex' );
const aw = require( './add-attractions-wikitext.js' );
const mapMod = require( './coord-picker-map.js' );
const { useHistoricImagery } = require( './coord-picker-history.js' );

const api = new mw.Api();

const SEGMENTS = [
	{ field: 'class', label: 'Class' },
	{ field: 'environment', label: 'Environment' },
	{ field: 'containment', label: 'Containment' },
	{ field: 'exit', label: 'Exit' }
];

// Carried from the slide above into a new one: a park's slides tend to share
// them, placeholder names included (a park with no signage has none named),
// and the source (one page listing the park's slides). Name, type, lanes,
// products, measurements and the pin never are.
const INHERITED = [ 'placeholder', 'class', 'environment', 'containment', 'exit',
	'section', 'manufacturer', 'opened', 'source' ];
// Only from a slide added here, never from a table row: the last row of a
// former table says nothing about the next new slide.
const INHERITED_FATE = [ 'status', 'closed', 'fate', 'closedSource' ];
const SOURCES = [ 'source', 'closedSource' ];

// What "Copy to other slides" can hand on, a group per line.
const COPYABLE = [
	{ key: 'status', label: 'Status, closed and fate', fields: [ 'status', 'closed', 'fate' ] },
	{ key: 'class', label: 'Class', fields: [ 'class' ] },
	{ key: 'environment', label: 'Environment', fields: [ 'environment' ] },
	{ key: 'containment', label: 'Containment', fields: [ 'containment' ] },
	{ key: 'exit', label: 'Exit', fields: [ 'exit' ] },
	{ key: 'section', label: 'Section', fields: [ 'section' ] },
	{ key: 'opened', label: 'Opened', fields: [ 'opened' ] },
	{ key: 'manufacturer', label: 'Manufacturer', fields: [ 'manufacturer' ] },
	{ key: 'source', label: 'Source', fields: [ 'source' ] },
	{ key: 'closedSource', label: 'Source for the closing', fields: [ 'closedSource' ] }
];

// The cells of a table row the dialog can change, and so writes back.
const SYNCED = [ 'class', 'types', 'opened', 'manufacturer', 'closed', 'fate' ];

function blankSource() {
	return { url: '', title: '', transTitle: '', website: '', language: '', date: '',
		archiveUrl: '', archiveDate: '', urlStatus: '', accessDate: '' };
}

// The tables a park's attractions are stored in, for the existing pins and
// for the purge after a create.
const ATTRACTION_TABLES = [ 'Water_Slides', 'Rides', 'Roller_Coasters' ];

const WORLD = { center: [ 20, 0 ], zoom: 2 };

// What a slide no longer running at the park can be, as Module:Status names
// them. Moved elsewhere is not one of them: that is a stint (DR-006).
const FORMER_STATUSES = [
	{ value: 'defunct', label: 'Defunct' },
	{ value: 'in storage', label: 'In storage' },
	{ value: 'standing but not operating', label: 'Standing but not operating' },
	{ value: 'unknown', label: 'Unknown' }
];
const NEW_STATUSES = [ { value: 'operating', label: 'Operating' } ].concat( FORMER_STATUSES );
// MediaWiki's rate limits count per minute.
const RATE_WAIT_MS = 30000;
const RATE_RETRIES = 4;
const DRAFT_PREFIX = 'aa-draft:';

function escapeSql( value ) {
	return String( value == null ? '' : value ).replace( /\\/g, '\\\\' ).replace( /'/g, "\\'" );
}

// A Matomo event valued by the number of slides, queued until matomo.js loads.
function countSlides( action, n ) {
	if ( n ) {
		( window._paq = window._paq || [] ).push( [ 'trackEvent', 'Add attractions', action, 'Water slides', n ] );
	}
}

// jQuery promise → native, keeping the API's error code.
function settle( jq ) {
	return new Promise( function ( resolve, reject ) {
		jq.then( resolve, function ( code, data ) { reject( { code: code, data: data } ); } );
	} );
}

function slideColor() {
	const v = getComputedStyle( document.documentElement ).getPropertyValue( '--t-type-slide' ).trim();
	return v || '#3b6db4';
}

function readDraft( page ) {
	try {
		const raw = window.localStorage.getItem( DRAFT_PREFIX + page );
		const rows = raw && JSON.parse( raw );
		return Array.isArray( rows ) ? rows : [];
	} catch ( e ) {
		return [];
	}
}

function writeDraft( page, rows ) {
	try {
		if ( rows.length ) {
			window.localStorage.setItem( DRAFT_PREFIX + page, JSON.stringify( rows ) );
		} else {
			window.localStorage.removeItem( DRAFT_PREFIX + page );
		}
	} catch ( e ) {}
}

module.exports = exports = defineComponent( {
	name: 'AddAttractionsDialog',
	components: { CdxDialog, CdxMessage, CdxButton, CdxTextInput, CdxSelect, CdxCheckbox, CdxLookup },

	setup() {
		const isOpen = ref( false );
		const loading = ref( true );
		const fatal = ref( '' );
		const restored = ref( false );
		const moved = ref( [] );
		const busy = ref( false );
		const finished = ref( false );
		const finishedText = ref( '' );
		const failures = ref( 0 );
		const payloadPage = ref( '' );

		const park = ref( null );
		const vocab = ref( aw.vocabulary( null ) );
		const rows = ref( [] );
		const selectedId = ref( null );
		const exists = ref( {} ); // title → true/false, as the wiki last said

		const mapEl = ref( null );
		const h = useHistoricImagery( function () { return pm; } );
		const basemap = h.basemap;
		const zoom = ref( 0 );
		const mapReady = ref( false );
		const nameInput = ref( null );

		// Shared by every row: what the park's own pages and the wiki's water
		// slide products offer as suggestions.
		const sections = ref( [] );
		const makers = ref( [] );
		const products = ref( [] ); // [{ page, name, maker }]
		const variants = ref( {} ); // product page → [named variants]
		const moreOpen = ref( false );
		const parkTable = ref( '' ); // aw.closedParkTable()
		const parkSources = ref( [] ); // the park page's own refs
		const copyFields = ref( [] );
		const copyIds = ref( [] );
		const copied = ref( '' );

		let pm = null;
		let draftLayer = null;
		let roster = []; // [{ page, name, lat, lon }] at this park already
		let entries = []; // every row the park's tables link, made or not
		let nextId = 1;
		let openSeq = 0;
		let existsTimer = null;

		const selected = computed( function () {
			return rows.value.filter( function ( r ) { return r.id === selectedId.value; } )[ 0 ] || null;
		} );

		// One slot's choices: every type the other slots haven't taken.
		function typeItemsFor( row, i ) {
			const taken = row.types.filter( function ( t, j ) { return j !== i && t; } );
			return [ { label: 'No type', value: '' } ].concat( vocab.value.type.filter( function ( t ) {
				return taken.indexOf( t ) === -1;
			} ).map( function ( t ) {
				return { label: t, value: t };
			} ) );
		}

		function titleOf( row ) {
			if ( row.fromTable || row.editTitle ) { return ( row.title || '' ).trim(); }
			return row.name.trim() && park.value ? aw.defaultTitle( row.name, park.value ) : '';
		}

		function normTitle( t ) {
			const s = String( t || '' ).replace( /_/g, ' ' ).replace( /\s+/g, ' ' ).trim();
			return s.charAt( 0 ).toUpperCase() + s.slice( 1 );
		}

		// A table row being made under another title than the one the table links.
		function retitled( row ) {
			return row.fromTable && normTitle( row.title ) !== normTitle( row.tableTitle );
		}

		function titleProblem( row ) {
			if ( row.done || ( row.fromTable && !retitled( row ) ) ) { return ''; }
			const t = normTitle( titleOf( row ) );
			if ( !t ) { return ''; }
			if ( /[#<>[\]|{}]/.test( t ) ) { return 'A title can’t contain # < > [ ] | { }.'; }
			const twin = rows.value.some( function ( r ) {
				return r !== row && !r.done && normTitle( titleOf( r ) ) === t;
			} );
			if ( twin ) { return 'Another slide here has this title.'; }
			if ( exists.value[ t ] ) { return 'A page with this title already exists. Change it.'; }
			return '';
		}

		// A new slide can be anything; a row from a former table, or from a
		// closed park, is one of the ways of not operating; a row under an
		// operating heading is operating.
		function statusesFor( row ) {
			if ( !row.fromTable ) { return NEW_STATUSES; }
			return row.kind !== 'present' ? FORMER_STATUSES : [];
		}

		function statusProblem( row ) {
			return !row.done && statusesFor( row ).length && !row.status ?
				'The table doesn’t say what became of it. Pick one.' : '';
		}

		function detailProblem( row ) {
			if ( row.done ) { return ''; }
			const loose = row.products.some( function ( l ) { return !l.page && String( l.input || '' ).trim(); } );
			if ( loose ) { return 'Pick the product from the list, or remove it.'; }
			const closing = row.status !== 'operating' && aw.sourceProblem( row.closedSource );
			return aw.sourceProblem( row.source ) || ( closing ? 'Source for the closing: ' + closing : '' ) ||
				aw.factProblem( row );
		}

		const parkTableText = computed( function () {
			const p = park.value;
			const when = p && p.closed ? ' in ' + p.closed : '';
			if ( parkTable.value === 'convert' ) {
				return 'The park closed' + when + ', so its slides come in as defunct. Create turns its operating ' +
					'water slides table into a defunct one, with Closed and Fate columns.';
			}
			if ( parkTable.value === 'manual' ) {
				return 'The park closed' + when + ', so its slides come in as defunct, but its table sits under an ' +
					'Operating heading. Move it to a Defunct one by hand.';
			}
			return '';
		} );

		// A row left blank (an Add pressed once too often) is not a page to make.
		const pending = computed( function () {
			return rows.value.filter( function ( r ) {
				return !r.done && ( r.fromTable || r.name.trim() || r.lat != null );
			} );
		} );

		const ready = computed( function () {
			return pending.value.filter( function ( r ) {
				return r.name.trim() && titleOf( r ) && !titleProblem( r ) && !detailProblem( r ) && !statusProblem( r ) &&
					exists.value[ normTitle( titleOf( r ) ) ] === false;
			} );
		} );

		const canCreate = computed( function () {
			return !busy.value && !loading.value && pending.value.length > 0 &&
				ready.value.length === pending.value.length;
		} );

		const primaryAction = computed( function () {
			if ( fatal.value ) { return null; }
			if ( finished.value ) { return { label: 'Done', actionType: 'progressive' }; }
			const n = pending.value.length;
			return {
				label: busy.value ? 'Creating…' : 'Create ' + n + ' page' + ( n === 1 ? '' : 's' ),
				actionType: 'progressive',
				disabled: !canCreate.value
			};
		} );

		const defaultAction = computed( function () {
			return finished.value ? null : { label: 'Cancel', disabled: busy.value };
		} );

		const canPlace = computed( function () {
			return !!selected.value && !selected.value.done && !busy.value && zoom.value >= mapMod.MIN_ZOOM;
		} );

		const mapHint = computed( function () {
			const row = selected.value;
			if ( !mapReady.value ) { return 'Loading the map…'; }
			if ( !row || row.done ) { return 'Pick a slide in the list to place it.'; }
			const name = row.name.trim() || 'the slide';
			if ( zoom.value < mapMod.MIN_ZOOM ) { return 'Zoom in closer to place ' + name + '.'; }
			return row.lat == null ?
				'Click where ' + name + ' starts, where riders set off.' :
				'Click again to move ' + name + '.';
		} );

		function facts( row ) {
			const lanes = parseInt( row.lanes, 10 );
			const gone = row.status && row.status !== 'operating' ?
				FORMER_STATUSES.filter( function ( st ) { return st.value === row.status; } ).map( function ( st ) { return st.label; } )[ 0 ] : '';
			const racer = row.types.indexOf( 'Racer' ) !== -1;
			return [ gone, row.class, row.types.filter( Boolean ).join( ' / ' ),
				lanes > 1 ? lanes + ( racer ? ' lanes' : ' slides' ) : '',
				row.placeholder ? 'placeholder name' : '' ].filter( Boolean ).join( ' · ' );
		}

		function rowState( row ) {
			if ( row.done ) { return { text: 'Created', tone: 'done' }; }
			if ( row.creating ) { return { text: 'Creating…', tone: 'subtle' }; }
			if ( titleProblem( row ) ) { return { text: 'Check the title', tone: 'warn' }; }
			if ( statusProblem( row ) ) { return { text: 'Pick a status', tone: 'warn' }; }
			if ( detailProblem( row ) ) { return { text: 'Check the details', tone: 'warn' }; }
			if ( row.lat == null ) { return { text: 'Not placed', tone: 'subtle' }; }
			return { text: 'Placed', tone: 'subtle' };
		}

		function coordText( row ) {
			return aw.formatCoord( row.lat ) + ', ' + aw.formatCoord( row.lon );
		}

		function pageUrl( title ) {
			return mw.util.getUrl( title );
		}

		// ── more details ─────────────────────────────────────────────────────

		function onMoreToggle( ev ) {
			moreOpen.value = ev.target.open;
		}

		function hostOf( url ) {
			const m = /^https?:\/\/(?:www\.)?([^/?#\s]+)/i.exec( String( url || '' ).trim() );
			return m ? m[ 1 ] : '';
		}

		function productOf( page ) {
			return products.value.filter( function ( p ) { return p.page === page; } )[ 0 ] || null;
		}

		// What is set, on the closed line, so a row says it without opening.
		function moreFacts( row ) {
			const bits = [ row.section, row.manufacturer ];
			row.products.forEach( function ( l ) {
				const p = l.page && productOf( l.page );
				if ( p ) { bits.push( p.name + ( l.variant ? ' ' + l.variant : '' ) ); }
			} );
			bits.push( row.opened );
			aw.FACTS.forEach( function ( f ) {
				const v = String( row[ f.key ] || '' ).trim();
				if ( v ) { bits.push( f.label.toLowerCase() + ' ' + v + ( unitOf( f ) ? ' ' + unitOf( f ) : '' ) ); }
			} );
			if ( row.source.url.trim() ) { bits.push( 'source: ' + sourceHost( row.source ) ); }
			if ( row.status !== 'operating' && row.closedSource.url.trim() ) {
				bits.push( 'closing source: ' + sourceHost( row.closedSource ) );
			}
			// Plain text: a table's ''2004 or earlier'' would show its quote marks.
			const text = bits.map( function ( b ) {
				return String( b || '' ).replace( /'{2,}/g, '' ).trim();
			} ).filter( Boolean ).join( ' · ' );
			return text || 'Section, manufacturer, product, opened, size, source';
		}

		function unitOf( f ) {
			return aw.isUS( park.value ) ? f.imperial : f.metric;
		}

		// The site a source is from, not the Wayback Machine holding it.
		function sourceHost( s ) {
			const a = aw.archiveParts( s.url );
			return hostOf( a ? a.url : s.url ) || s.url;
		}

		// ── sources ──────────────────────────────────────────────────────────

		function sourceSlots( row ) {
			const slots = [ { key: 'source', legend: 'Source',
				hint: 'Cited on the opening sentence, with today as the access date.' } ];
			if ( row.status !== 'operating' ) {
				slots.push( { key: 'closedSource', legend: 'Source for the closing',
					hint: 'Cited on the sentence saying when it closed. Leave it empty if the source above says so.' } );
			}
			return slots;
		}

		// Sources already in play: the park page's own refs, then what the
		// other slides here cite. One per address.
		function sourcePool( row, key ) {
			const seen = {};
			const out = [];
			const take = function ( s, from ) {
				const url = s && String( s.url || '' ).trim();
				if ( !url || seen[ url ] || !String( s.title || '' ).trim() ) { return; }
				seen[ url ] = true;
				out.push( { source: s, from: from } );
			};
			const own = String( row[ key ].url || '' ).trim();
			if ( own ) { seen[ own ] = true; }
			parkSources.value.forEach( function ( s ) { take( s, 'park' ); } );
			rows.value.forEach( function ( r ) {
				if ( r === row ) { return; }
				SOURCES.forEach( function ( k ) { take( r[ k ], 'slide' ); } );
			} );
			return out;
		}

		function knownSources( row, key ) {
			return sourcePool( row, key ).map( function ( x ) {
				const s = x.source;
				return { value: s.url, label: s.title,
					description: [ sourceHost( s ), s.date, x.from === 'park' ? 'cited on the park page' : '' ]
						.filter( Boolean ).join( ' · ' ) };
			} );
		}

		function fillSource( row, key, url ) {
			const hit = sourcePool( row, key ).filter( function ( x ) { return x.source.url === url; } )[ 0 ];
			if ( hit ) { row[ key ] = Object.assign( blankSource(), hit.source ); }
		}

		function archiveNote( s ) {
			const a = aw.archiveParts( s && s.url );
			if ( a ) {
				return 'An archived copy of ' + a.url + ' from ' + a.archiveDate +
					'. Cited as a dead link, with no access date.';
			}
			return s && s.archiveUrl ? 'Cited with its archived copy, as the park page cites it.' : '';
		}

		// ── copying to other slides ──────────────────────────────────────────

		function hasValue( row, c ) {
			if ( c.key === 'status' ) { return statusesFor( row ).length > 0 && !!row.status; }
			if ( c.key === 'closedSource' ) { return row.status !== 'operating' && !!row.closedSource.url.trim(); }
			if ( c.key === 'source' ) { return !!row.source.url.trim(); }
			return !!String( row[ c.key ] || '' ).trim();
		}

		function copyFieldsFor( row ) {
			return COPYABLE.filter( function ( c ) { return hasValue( row, c ); } );
		}

		function copyCandidates( row ) {
			return rows.value.filter( function ( r ) { return r !== row && !r.done; } );
		}

		// The slides sharing this one's first word: "Ostrov Aquatube 1" and
		// the other Ostrov slides are one area's.
		function copyGroup( row ) {
			const m = /^(\S+)\s+\S/.exec( row.name.trim() );
			const word = m ? m[ 1 ] : '';
			const ids = word ? copyCandidates( row ).filter( function ( r ) {
				return r.name.trim().indexOf( word + ' ' ) === 0;
			} ).map( function ( r ) { return r.id; } ) : [];
			return { word: word, ids: ids };
		}

		function pickTargets( row, which ) {
			copyIds.value = which === 'all' ? copyCandidates( row ).map( function ( r ) { return r.id; } ) :
				which === 'group' ? copyGroup( row ).ids.slice() : [];
		}

		function copyTo( row ) {
			const wanted = COPYABLE.filter( function ( c ) { return copyFields.value.indexOf( c.key ) !== -1 && hasValue( row, c ); } );
			let n = 0;
			copyCandidates( row ).forEach( function ( r ) {
				if ( copyIds.value.indexOf( r.id ) === -1 ) { return; }
				let any = false;
				wanted.forEach( function ( c ) {
					// A status the target can't take (an operating table's row)
					// is left alone, and its closing with it.
					if ( c.key === 'status' && !statusesFor( r ).some( function ( st ) { return st.value === row.status; } ) ) { return; }
					c.fields.forEach( function ( k ) {
						r[ k ] = SOURCES.indexOf( k ) !== -1 ? Object.assign( blankSource(), row[ k ] ) : row[ k ];
					} );
					any = true;
				} );
				if ( any ) { n++; }
			} );
			copied.value = n ? 'Copied to ' + n + ' slide' + ( n === 1 ? '' : 's' ) + '.' : 'Nothing to copy to those slides.';
		}

		watch( selectedId, function () {
			copyFields.value = [];
			copyIds.value = [];
			copied.value = '';
		} );

		// ── what a table row changed ─────────────────────────────────────────

		function snapshot( row ) {
			const out = {};
			SYNCED.forEach( function ( k ) {
				out[ k ] = k === 'types' ? row.types.filter( Boolean ) : String( row[ k ] || '' ).trim();
			} );
			return out;
		}

		// The fields of a table row changed in the dialog, which its cells take.
		function changedFields( row ) {
			if ( !row.orig ) { return []; }
			const now = snapshot( row );
			return SYNCED.filter( function ( k ) { return JSON.stringify( now[ k ] ) !== JSON.stringify( row.orig[ k ] ); } );
		}

		// A row as the draft keeps it.
		function draftOf( row ) {
			const copy = Object.assign( {}, row );
			[ 'id', 'creating', 'error', 'done', 'orig', 'pristine' ].forEach( function ( k ) { delete copy[ k ]; } );
			return copy;
		}

		function edited( row ) {
			return JSON.stringify( draftOf( row ) ) !== row.pristine;
		}

		// A free-text field's suggestions: what contains the typed text.
		function suggest( list, input ) {
			const q = String( input || '' ).trim().toLowerCase();
			return list.filter( function ( v ) {
				return !q || v.toLowerCase().indexOf( q ) !== -1;
			} ).slice( 0, 30 ).map( function ( v ) { return { label: v, value: v }; } );
		}

		// The maker narrows the products when it has any; it never hides them
		// all ("I know the product, not its maker" is a real way in).
		function productItems( row, line ) {
			const maker = String( row.manufacturer || '' ).trim().toLowerCase();
			let list = products.value;
			const ofMaker = maker ? list.filter( function ( p ) { return p.maker.toLowerCase() === maker; } ) : [];
			if ( ofMaker.length ) { list = ofMaker; }
			const q = String( line.input || '' ).trim().toLowerCase();
			const picked = line.page && productOf( line.page );
			if ( q && !( picked && picked.name.toLowerCase() === q ) ) {
				list = list.filter( function ( p ) {
					return p.name.toLowerCase().indexOf( q ) !== -1 || p.page.toLowerCase().indexOf( q ) !== -1;
				} );
			}
			return list.slice( 0, 40 ).map( function ( p ) {
				return { label: p.name, value: p.page, description: p.maker };
			} );
		}

		function variantItems( line ) {
			const named = ( line.page && variants.value[ line.page ] ) || [];
			if ( !named.length ) { return []; }
			return [ { label: 'Not known', value: '' } ].concat( named.map( function ( v ) {
				return { label: v, value: v };
			} ) );
		}

		function addProduct( row ) {
			row.products.push( { page: null, input: '', variant: '' } );
		}

		// A product names its maker, so an empty manufacturer is filled from it.
		function pickProduct( row, line ) {
			const p = line.page && productOf( line.page );
			if ( !p ) { return; }
			line.input = p.name;
			if ( ( variants.value[ p.page ] || [] ).indexOf( line.variant ) === -1 ) { line.variant = ''; }
			if ( !String( row.manufacturer || '' ).trim() && p.maker ) { row.manufacturer = p.maker; }
		}

		// ── rows ─────────────────────────────────────────────────────────────

		function blankRow() {
			return { id: nextId++, name: '', placeholder: false, title: '', editTitle: false, fromTable: false,
				tableTitle: '', converted: false, orig: null, pristine: '',
				class: '', types: [ '' ], lanes: '', environment: '', containment: '', exit: '',
				section: '', sectionPick: null, manufacturer: '', manufacturerPick: null, opened: '',
				height: '', length: '', minHeight: '', minAge: '', maxAge: '',
				products: [], source: blankSource(), closedSource: blankSource(), lat: null, lon: null,
				kind: 'present', status: 'operating', closed: '', fate: '', replacement: null,
				creating: false, done: false, error: '' };
		}

		function focusName() {
			nextTick( function () {
				const input = nameInput.value;
				if ( input && input.focus ) { input.focus(); }
			} );
		}

		function nameRef( el ) {
			nameInput.value = el;
		}

		function addRow() {
			if ( busy.value ) { return; }
			const row = blankRow();
			const above = rows.value.filter( function ( r ) { return !r.done; } ).pop();
			const copy = function ( k ) {
				row[ k ] = SOURCES.indexOf( k ) !== -1 ? Object.assign( blankSource(), above[ k ] ) : above[ k ];
			};
			if ( above ) { INHERITED.forEach( copy ); }
			if ( above && !above.fromTable ) {
				INHERITED_FATE.forEach( copy );
			} else if ( aw.parkClosed( park.value ) ) {
				// Nothing at a closed park is operating.
				row.status = 'defunct';
				row.closed = park.value.closed;
			}
			rows.value.push( row );
			selectedId.value = row.id;
			focusName();
		}

		function removeRow( row ) {
			const i = rows.value.indexOf( row );
			rows.value.splice( i, 1 );
			const next = rows.value[ Math.min( i, rows.value.length - 1 ) ];
			selectedId.value = next ? next.id : null;
		}

		function select( id ) {
			selectedId.value = selectedId.value === id ? null : id;
		}

		function toggle( row, field, value ) {
			row[ field ] = row[ field ] === value ? '' : value;
		}

		function editTitle( row ) {
			row.title = titleOf( row );
			row.editTitle = true;
		}

		function unplace( row ) {
			row.lat = null;
			row.lon = null;
		}

		// ── title checks ─────────────────────────────────────────────────────

		function checkTitles() {
			const want = [];
			rows.value.forEach( function ( r ) {
				const t = normTitle( titleOf( r ) );
				if ( t && !r.done && !( t in exists.value ) && !/[#<>[\]|{}]/.test( t ) ) { want.push( t ); }
			} );
			if ( !want.length ) { return; }
			const batch = want.slice( 0, 50 );
			settle( api.get( { action: 'query', titles: batch.join( '|' ), formatversion: 2 } ) ).then( function ( data ) {
				const next = Object.assign( {}, exists.value );
				const norm = {};
				( ( data.query && data.query.normalized ) || [] ).forEach( function ( n ) { norm[ n.to ] = n.from; } );
				( ( data.query && data.query.pages ) || [] ).forEach( function ( p ) {
					next[ normTitle( norm[ p.title ] || p.title ) ] = !p.missing && !p.invalid;
					next[ normTitle( p.title ) ] = !p.missing && !p.invalid;
				} );
				exists.value = next;
				if ( want.length > batch.length ) { checkTitles(); }
			}, function () {} );
		}

		watch( function () {
			return rows.value.map( titleOf ).join( '\n' );
		}, function () {
			clearTimeout( existsTimer );
			existsTimer = setTimeout( checkTitles, 350 );
		} );

		// Drafts: everything not yet created, per park. A table row is kept
		// once it has been worked on (a pin, a type), and comes back onto the
		// table's row when the dialog opens again.
		watch( rows, function () {
			if ( !park.value || loading.value ) { return; }
			writeDraft( park.value.page, rows.value.filter( function ( r ) {
				return !r.done && ( r.fromTable ? edited( r ) : ( r.name.trim() || r.lat != null ) );
			} ).map( draftOf ) );
		}, { deep: true } );

		// ── the map ──────────────────────────────────────────────────────────

		function drawPins() {
			if ( !pm || !pm.map ) { return; }
			const L = pm.L;
			draftLayer.clearLayers();
			const color = slideColor();
			rows.value.forEach( function ( r ) {
				if ( r.lat == null ) { return; }
				const on = r.id === selectedId.value;
				L.circleMarker( [ r.lat, r.lon ], {
					radius: on ? 9 : 7,
					weight: 2,
					color: '#fff',
					fillColor: color,
					fillOpacity: 1,
					bubblingMouseEvents: false
				} ).bindTooltip( r.name.trim() || 'New water slide', {
					permanent: true,
					direction: 'right',
					offset: [ on ? 11 : 9, 0 ],
					className: 'cpk-label cpk-label--subject' + ( on ? ' aa-label--on' : '' ),
					interactive: false
				} ).on( 'click', function () {
					if ( !busy.value ) { selectedId.value = r.id; }
				} ).addTo( draftLayer );
			} );
		}

		watch( function () {
			return rows.value.map( function ( r ) {
				return [ r.id, r.name, r.lat, r.lon ].join( '\u0001' );
			} ).join( '\n' ) + '|' + selectedId.value;
		}, drawPins );

		function onMapClick( e ) {
			const row = selected.value;
			if ( !canPlace.value || !row ) { return; }
			const at = e.latlng.wrap();
			row.lat = at.lat;
			row.lon = at.lng;
		}

		function startView( p ) {
			if ( p.lat != null && p.lon != null ) {
				return Promise.resolve( { center: [ p.lat, p.lon ], zoom: mapMod.MIN_ZOOM } );
			}
			const placed = roster.filter( function ( r ) { return r.lat != null; } );
			if ( placed.length ) {
				return Promise.resolve( { center: [ placed[ 0 ].lat, placed[ 0 ].lon ], zoom: mapMod.MIN_ZOOM } );
			}
			const query = [ p.name, p.location, p.state, p.country ].filter( Boolean ).join( ', ' );
			return mapMod.geocode( query ).then( function ( bounds ) {
				return bounds ? { bounds: bounds } : WORLD;
			} );
		}

		function buildMap( L, view, seq ) {
			if ( seq !== openSeq || pm || !isOpen.value || !mapEl.value ) { return; }
			pm = new mapMod.PickerMap( mapEl.value, {
				picking: false,
				onChange: function () {
					zoom.value = pm.map.getZoom();
					h.onMapChange();
				}
			} );
			pm.init( L, view, basemap.value );
			h.onMapBuilt();
			const placed = roster.filter( function ( r ) { return r.lat != null; } );
			placed.forEach( function ( r ) { pm.addPin( r.name, r.lat, r.lon ); } );
			// A park with slides already placed opens on them, as close as
			// they allow: that is where the next one will be.
			if ( placed.length > 1 ) {
				pm.map.fitBounds( placed.map( function ( r ) { return [ r.lat, r.lon ]; } ),
					{ padding: [ 48, 48 ], maxZoom: 19, animate: false } );
			}
			draftLayer = L.layerGroup().addTo( pm.map );
			pm.map.on( 'click', onMapClick );
			zoom.value = pm.map.getZoom();
			mapReady.value = true;
			drawPins();
		}

		// ── loading ──────────────────────────────────────────────────────────

		function cargoRoster( page ) {
			const where = "Park='[[" + escapeSql( page ) + "]]' OR Park LIKE '[[" + escapeSql( page ) + "|%'";
			return Promise.all( ATTRACTION_TABLES.map( function ( table ) {
				return settle( api.get( {
					action: 'cargoquery',
					tables: table,
					fields: '_pageName=page,Name=name,Coord__lat=lat,Coord__lon=lon,Section=section',
					where: where,
					limit: 500,
					format: 'json'
				} ) ).then( function ( d ) {
					return ( d.cargoquery || [] ).map( function ( r ) {
						const t = r.title || {};
						const lat = parseFloat( t.lat );
						const lon = parseFloat( t.lon );
						return { page: t.page, name: t.name || t.page, section: t.section || '',
							lat: isFinite( lat ) ? lat : null, lon: isFinite( lon ) ? lon : null };
					} );
				}, function () { return []; } );
			} ) ).then( function ( lists ) { return [].concat.apply( [], lists ); } );
		}

		function readPage( page ) {
			return settle( api.get( {
				action: 'query', prop: 'revisions', rvprop: 'content', rvslots: 'main',
				titles: page, formatversion: 2
			} ) ).then( function ( data ) {
				const p = data.query && data.query.pages && data.query.pages[ 0 ];
				if ( !p || p.missing || !p.revisions ) { throw new Error( 'missing' ); }
				return p.revisions[ 0 ].slots.main.content;
			} );
		}

		// [[Target|label]] or plain text → the target.
		function linkTarget( value ) {
			const m = /\[\[([^\]|]+)/.exec( String( value || '' ) );
			return ( m ? m[ 1 ] : String( value || '' ) ).trim();
		}

		function readProducts() {
			const get = function ( params ) {
				return settle( api.get( Object.assign( { action: 'cargoquery', limit: 500, format: 'json' }, params ) ) )
					.then( function ( d ) {
						return ( d.cargoquery || [] ).map( function ( r ) { return r.title || {}; } );
					}, function () { return []; } );
			};
			return Promise.all( [
				get( { tables: 'Water_Slide_Products', fields: '_pageName=page,Name=name,Manufacturer=maker',
					order_by: 'Name' } ),
				get( { tables: 'Water_Slide_Product_Variants', fields: 'Parent_Product=parent,Variant_Name=variant',
					where: "Variant_Name <> ''", order_by: 'Variant_Name' } )
			] ).then( function ( res ) {
				const list = res[ 0 ].filter( function ( r ) { return r.page; } ).map( function ( r ) {
					return { page: r.page, name: r.name || r.page.replace( /\s*\([^)]*\)$/, '' ), maker: linkTarget( r.maker ) };
				} );
				const byParent = {};
				res[ 1 ].forEach( function ( r ) {
					if ( !r.parent || !r.variant ) { return; }
					( byParent[ r.parent ] = byParent[ r.parent ] || [] ).push( r.variant );
				} );
				return { list: list, variants: byParent };
			} );
		}

		function readVocab() {
			return settle( api.get( {
				action: 'templatedata', titles: 'Template:Infobox water slide',
				lang: mw.config.get( 'wgUserLanguage' ), formatversion: 2
			} ) ).then( function ( d ) {
				const pages = d.pages || {};
				const first = pages[ Object.keys( pages )[ 0 ] ];
				return aw.vocabulary( first && first.params );
			}, function () { return aw.vocabulary( null ); } );
		}

		// The table's own links that have no page yet, as rows to finish.
		function redLinks( entries ) {
			const titles = entries.map( function ( e ) { return e.title; } );
			const chunks = [];
			for ( let i = 0; i < titles.length; i += 50 ) { chunks.push( titles.slice( i, i + 50 ) ); }
			const missing = {};
			return Promise.all( chunks.map( function ( chunk ) {
				return settle( api.get( { action: 'query', titles: chunk.join( '|' ), formatversion: 2 } ) )
					.then( function ( data ) {
						const norm = {};
						( ( data.query && data.query.normalized ) || [] ).forEach( function ( n ) { norm[ n.to ] = n.from; } );
						( ( data.query && data.query.pages ) || [] ).forEach( function ( p ) {
							if ( p.missing ) { missing[ norm[ p.title ] || p.title ] = true; }
						} );
					}, function () {} );
			} ) ).then( function () {
				return entries.filter( function ( e ) { return missing[ e.title ]; } );
			} );
		}

		function known( list, value ) {
			return list.indexOf( value ) !== -1 ? value : '';
		}

		/**
		 * @param {Object} payload { page }
		 */
		function open( payload ) {
			if ( pm ) {
				pm.destroy();
				pm = null;
			}
			mapReady.value = false;
			const seq = ++openSeq;
			payloadPage.value = payload.page;
			isOpen.value = true;
			loading.value = true;
			fatal.value = '';
			restored.value = false;
			moved.value = [];
			busy.value = false;
			finished.value = false;
			failures.value = 0;
			rows.value = [];
			exists.value = {};
			selectedId.value = null;
			parkTable.value = '';
			parkSources.value = [];
			entries = [];

			Promise.all( [ readPage( payload.page ), readVocab(), cargoRoster( payload.page ), readProducts() ] ).then( function ( res ) {
				if ( seq !== openSeq ) { return; }
				const p = aw.readPark( res[ 0 ], payload.page );
				if ( !p ) {
					fatal.value = 'This page has no park infobox to take the park’s details from.';
					return;
				}
				park.value = p;
				parkTable.value = aw.closedParkTable( res[ 0 ], p );
				parkSources.value = aw.parkRefs( res[ 0 ] );
				entries = aw.tableEntries( res[ 0 ], p );
				vocab.value = res[ 1 ];
				roster = res[ 2 ];
				products.value = res[ 3 ].list;
				variants.value = res[ 3 ].variants;
				const uniq = function ( xs ) {
					return Array.from( new Set( xs.map( function ( x ) { return String( x || '' ).trim(); } ).filter( Boolean ) ) )
						.sort( function ( a, b ) { return a.localeCompare( b ); } );
				};
				sections.value = uniq( roster.map( function ( r ) { return r.section; } ) );
				makers.value = uniq( res[ 3 ].list.map( function ( r ) { return r.maker; } ) );
				return redLinks( entries ).then( function ( reds ) {
					if ( seq !== openSeq ) { return; }
					const v = vocab.value;
					// A former slide that moved is made at the park it went to.
					moved.value = reds.filter( function ( e ) { return e.relocated; } )
						.map( function ( e ) { return e.name; } );
					const list = reds.filter( function ( e ) { return !e.relocated; } ).map( function ( e ) {
						const row = Object.assign( blankRow(), {
							name: e.name, title: e.title, tableTitle: e.title, fromTable: true,
							kind: e.kind, status: e.status, closed: e.closed, fate: e.fate,
							replacement: e.replacement, converted: e.converted,
							class: known( v.class, e.class ),
							types: ( function () {
								const ts = e.types.filter( function ( t ) { return v.type.indexOf( t ) !== -1; } );
								return ts.length ? ts : [ '' ];
							}() ),
							manufacturer: e.manufacturer, opened: e.opened
						} );
						row.orig = snapshot( row );
						row.pristine = JSON.stringify( draftOf( row ) );
						return row;
					} );
					const byTitle = {};
					list.forEach( function ( r ) { byTitle[ normTitle( r.tableTitle ) ] = r; } );
					// What the table says stays the table's; the rest is the draft's.
					const OWN = [ 'fromTable', 'tableTitle', 'kind', 'converted', 'replacement' ];
					let back = 0;
					const draft = [];
					readDraft( p.page ).forEach( function ( d ) {
						const r = Object.assign( blankRow(), d, { id: nextId++, done: false, creating: false, error: '' } );
						// Saved before types became a list, or before a slide had
						// two sources and their fuller shape.
						if ( !Array.isArray( d.types ) ) { r.types = [ d.type || '' ]; }
						delete r.type;
						SOURCES.forEach( function ( k ) { r[ k ] = Object.assign( blankSource(), d[ k ] ); } );
						if ( !d.fromTable ) {
							draft.push( r );
							back++;
							return;
						}
						// A table row's draft lands on that row, if it is still
						// there to make.
						const row = byTitle[ normTitle( d.tableTitle ) ];
						if ( !row ) { return; }
						Object.keys( r ).forEach( function ( k ) {
							if ( k !== 'id' && k !== 'orig' && k !== 'pristine' && OWN.indexOf( k ) === -1 ) { row[ k ] = r[ k ]; }
						} );
						back++;
					} );
					restored.value = back > 0;
					rows.value = list.concat( draft );
					loading.value = false;
					if ( !rows.value.length ) {
						addRow();
					} else {
						selectedId.value = rows.value[ 0 ].id;
					}
					return Promise.all( [ mapMod.ensureLeaflet(), startView( p ) ] ).then( function ( m ) {
						return nextTick().then( function () { buildMap( m[ 0 ], m[ 1 ], seq ); } );
					} );
				} );
			} ).catch( function ( e ) {
				if ( seq !== openSeq ) { return; }
				fatal.value = e && e.message === 'missing' ?
					'Couldn’t read this page. Reload it and try again.' :
					'Something went wrong loading the park or the map. Check your connection and try again.';
			} );
		}

		function close() {
			openSeq++;
			clearTimeout( existsTimer );
			if ( pm ) {
				pm.destroy();
				pm = null;
			}
			mapReady.value = false;
			isOpen.value = false;
			if ( finished.value ) {
				window.location.reload();
			}
		}

		// ── creating ─────────────────────────────────────────────────────────

		function errorText( err ) {
			const code = err && err.code;
			if ( code === 'articleexists' ) { return 'A page with this title was created in the meantime.'; }
			if ( code === 'assertuserfailed' || code === 'assertnameduserfailed' ) {
				return 'You’ve been signed out. Sign in again in another tab, then press Create again.';
			}
			const info = err && err.data && err.data.error && err.data.error.info;
			return 'Couldn’t create this page' + ( info ? ': ' + info : '.' );
		}

		function today() {
			const d = new Date();
			const two = function ( n ) { return ( n < 10 ? '0' : '' ) + n; };
			return d.getFullYear() + '-' + two( d.getMonth() + 1 ) + '-' + two( d.getDate() );
		}

		function purge( titles ) {
			const uniq = Array.from( new Set( titles.filter( Boolean ) ) );
			const chunks = [];
			for ( let i = 0; i < uniq.length; i += 50 ) { chunks.push( uniq.slice( i, i + 50 ) ); }
			return chunks.reduce( function ( p, chunk ) {
				return p.then( function () {
					return settle( api.post( { action: 'purge', titles: chunk.join( '|' ), redirects: 1 } ) )
						.catch( function () {} );
				} );
			}, Promise.resolve() );
		}

		function andList( xs ) {
			return xs.length < 2 ? xs.join( '' ) : xs.slice( 0, -1 ).join( ', ' ) + ' and ' + xs[ xs.length - 1 ];
		}

		// What the park edit does, or '' when it has nothing to do.
		function parkSummary( made ) {
			if ( !made.length ) { return ''; }
			const added = made.filter( function ( s ) { return !s.fromTable; } );
			const updated = made.filter( function ( s ) {
				return s.fromTable && ( s.changed.length || normTitle( s.tableTitle ) !== s.title );
			} );
			const parts = [];
			if ( parkTable.value === 'convert' ) { parts.push( 'made the water slides table a defunct one (the park has closed)' ); }
			if ( added.length ) {
				parts.push( 'added ' + ( added.length === 1 ? added[ 0 ].name : added.length + ' water slides' ) + ' to the table' );
			}
			if ( updated.length ) {
				parts.push( 'updated ' + ( updated.length === 1 ? updated[ 0 ].name + '’s row' : updated.length + ' rows' ) );
			}
			if ( !parts.length ) { return ''; }
			const text = andList( parts );
			return text.charAt( 0 ).toUpperCase() + text.slice( 1 ) + ', with Add attractions';
		}

		/**
		 * The other half of a replaced/replacement pair whose page was made in
		 * an earlier run: it gets the link back to the one made now. A page
		 * that already names one is left as its editor wrote it.
		 * @param {Array} made
		 * @param {Array} linked collects the titles edited, for the purge
		 */
		function linkPairs( made, linked ) {
			const here = {};
			made.forEach( function ( s ) { here[ s.title ] = true; } );
			const todo = [];
			made.forEach( function ( s ) {
				const self = aw.productLink( { page: s.title, name: s.name } );
				if ( s.replacement && !here[ s.replacement.page ] ) {
					todo.push( { page: s.replacement.page, key: 'replaced', link: self,
						summary: 'Linked ' + self + ', the slide it replaced, with Add attractions' } );
				}
				if ( s.replaced && !here[ s.replaced.page ] ) {
					todo.push( { page: s.replaced.page, key: 'replacement', link: self,
						summary: 'Linked ' + self + ', the slide that replaced it, with Add attractions' } );
				}
			} );
			return todo.reduce( function ( chain, t ) {
				return chain.then( function () {
					return readPage( t.page ).then( function ( text ) {
						if ( !aw.linkBack( text, t.key, t.link ) ) { return; }
						return settle( api.edit( t.page, function ( rev ) {
							return { text: aw.linkBack( rev.content, t.key, t.link ) || rev.content,
								summary: t.summary, assert: 'user' };
						} ) ).then( function () { linked.push( t.page ); } );
					} ).catch( function () {} );
				} );
			}, Promise.resolve() );
		}

		function create() {
			if ( !canCreate.value ) { return; }
			busy.value = true;
			const p = park.value;
			const todo = pending.value.slice();
			const parkLink = '[[' + p.page + ']]';
			todo.forEach( function ( r ) { r.error = ''; } );

			// Table rows made under another title: every link to the old one,
			// in this run's pairs as on the park page, follows.
			const renamed = {};
			rows.value.forEach( function ( r ) {
				if ( retitled( r ) && !r.done ) { renamed[ normTitle( r.tableTitle ) ] = normTitle( r.title ); }
			} );
			const follow = function ( t ) { return renamed[ normTitle( t ) ] || normTitle( t ); };
			const withDate = function ( s ) {
				return String( s.url || '' ).trim() ? Object.assign( {}, s, { accessDate: s.accessDate || today() } ) : null;
			};

			const made = [];
			const step = todo.reduce( function ( chain, row ) {
				return chain.then( function () {
					row.creating = true;
					const title = normTitle( titleOf( row ) );
					const operating = row.status === 'operating';
					const slide = Object.assign( {}, row, {
						name: row.name.trim(),
						title: title,
						closed: operating ? '' : row.closed,
						fate: operating ? '' : row.fate,
						changed: row.fromTable ? changedFields( row ) : [],
						products: row.products.filter( function ( l ) { return l.page; } ).map( function ( l ) {
							const p = productOf( l.page );
							return { page: l.page, name: p ? p.name : l.input, variant: l.variant };
						} ),
						source: withDate( row.source ),
						closedSource: operating ? null : withDate( row.closedSource ),
						replacement: row.replacement && row.replacement.page ?
							{ page: follow( row.replacement.page ), name: row.replacement.name } : null,
						// The former slide the park's table says this one replaced,
						// whether it is made now or was before.
						replaced: ( function () {
							const was = entries.filter( function ( e ) {
								return e.replacement && follow( e.replacement.page ) === title;
							} )[ 0 ];
							return was ? { page: follow( was.title ), name: was.name } : null;
						}() )
					} );
					const text = aw.buildArticle( slide, p );
					// A long run can meet the account's edit rate limit: wait it
					// out and carry on, rather than failing every row after it.
					const attempt = function ( n ) {
						return settle( api.create( title, {
							summary: 'New water slide at ' + parkLink + ', made with Add attractions',
							assert: 'user'
						}, text ) ).catch( function ( err ) {
							if ( err && err.code === 'ratelimited' && n < RATE_RETRIES ) {
								row.error = 'Waiting for the wiki’s edit limit, then carrying on…';
								return new Promise( function ( r ) { setTimeout( r, RATE_WAIT_MS ); } ).then( function () {
									row.error = '';
									return attempt( n + 1 );
								} );
							}
							throw err;
						} );
					};
					return attempt( 0 ).then( function () {
						row.creating = false;
						row.done = true;
						row.title = title;
						made.push( slide );
					}, function ( err ) {
						row.creating = false;
						row.error = errorText( err );
						if ( err && err.code === 'articleexists' ) {
							const next = Object.assign( {}, exists.value );
							next[ title ] = true;
							exists.value = next;
						}
					} );
				} );
			}, Promise.resolve() );

			let parkError = '';
			const linked = [];
			step.then( function () {
				countSlides( 'Created', made.length );
				countSlides( 'Failed to create', todo.length - made.length );
				const summary = parkSummary( made );
				if ( !summary ) { return; }
				return settle( api.edit( p.page, function ( rev ) {
					return {
						text: aw.updatePark( rev.content, made, p ),
						summary: summary,
						assert: 'user'
					};
				} ) ).catch( function ( err ) {
					parkError = errorText( err ).replace( 'create this page', 'update the park’s table' );
				} );
			} ).then( function () {
				return linkPairs( made, linked );
			} ).then( function () {
				if ( !made.length ) { return; }
				// The navplates on the park's other pages are parse-time Cargo
				// lists; without this they miss the new slides until purged.
				return purge( [ p.page ].concat(
					roster.map( function ( r ) { return r.page; } ),
					made.map( function ( s ) { return s.title; } ),
					linked
				) );
			} ).then( function () {
				busy.value = false;
				const failed = todo.filter( function ( r ) { return !r.done; } );
				failures.value = failed.length + ( parkError ? 1 : 0 );
				if ( failed.length ) {
					selectedId.value = failed[ 0 ].id;
					finishedText.value = 'Created ' + made.length + ' of ' + todo.length +
						'. Fix the ones marked below and press Create again.' + ( parkError ? ' ' + parkError : '' );
					return;
				}
				finished.value = true;
				finishedText.value = 'Created ' + made.length + ' page' + ( made.length === 1 ? '' : 's' ) +
					( parkError ? '. ' + parkError + ' Add their rows by hand.' :
						' and refreshed ' + p.name + '’s pages.' );
				writeDraft( p.page, [] );
			} );
		}

		function onPrimary() {
			if ( finished.value ) {
				close();
				return;
			}
			create();
		}

		function onDefault() {
			if ( !busy.value ) { close(); }
		}

		function onToggle( value ) {
			if ( !value && !busy.value ) { close(); }
		}

		return Object.assign( h, {
			SEGMENTS,
			isOpen, loading, fatal, restored, moved, busy, finished, finishedText, failures, payloadPage,
			statusesFor, statusProblem, parkTableText,
			park, vocab, rows, selectedId, typeItemsFor, MAX_TYPES: aw.MAX_TYPES, mapEl, canPlace, mapHint,
			sections, makers, moreOpen, onMoreToggle, hostOf, moreFacts, suggest, productItems,
			variantItems, addProduct, pickProduct, detailProblem, aw, unitOf,
			sourceSlots, knownSources, fillSource, archiveNote,
			copyFields, copyIds, copied, copyFieldsFor, copyCandidates, copyGroup, pickTargets, copyTo,
			primaryAction, defaultAction,
			titleOf, titleProblem, retitled, facts, rowState, coordText, pageUrl, nameRef,
			addRow, removeRow, select, toggle, editTitle, unplace,
			open, onPrimary, onDefault, onToggle
		} );
	}
} );
</script>
