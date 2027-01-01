<template>
	<cdx-dialog
		class="rb-dialog"
		:open="isOpen"
		title="Resort box"
		:subtitle="page"
		close-button-label="Close"
		:use-close-button="phase !== 'running'"
		:primary-action="primaryAction"
		:default-action="defaultAction"
		@primary="onPrimary"
		@default="onDefault"
		@update:open="onToggle"
	>
		<cdx-message v-if="fatal" type="error">{{ fatal }}</cdx-message>
		<p v-else-if="loading" class="rb-status">Reading the resort boxes…</p>
		<template v-else>
			<p class="rb-intro">
				A resort box sits under the infobox on each park in a resort and links to
				the others. Every park page in the list shows the same box.
			</p>

			<div class="t-segmented" role="group" aria-label="Which resort">
				<button
					type="button"
					class="t-segmented__option"
					:disabled="phase !== 'review'"
					:aria-pressed="mode === 'existing' ? 'true' : 'false'"
					@click="setMode( 'existing' )"
				>Existing resort</button>
				<button
					type="button"
					class="t-segmented__option"
					:disabled="phase !== 'review'"
					:aria-pressed="mode === 'new' ? 'true' : 'false'"
					@click="setMode( 'new' )"
				>New resort</button>
			</div>

			<cdx-field v-if="mode === 'existing'" class="rb-field">
				<template #label>Resort</template>
				<template v-if="chosenResort && chosenResort.title === currentResort" #description>
					{{ page }} is in this resort.
				</template>
				<cdx-select
					v-model:selected="chosen"
					:menu-items="resortItems"
					:menu-config="{ visibleItemLimit: 8 }"
					:disabled="phase !== 'review'"
					default-label="Choose a resort"
				></cdx-select>
			</cdx-field>

			<template v-if="mode === 'new' || chosenResort">
				<cdx-field class="rb-field">
					<template #label>Resort name</template>
					<template #description>
						The heading of the box, after “Part of”. If the resort has its own article,
						write it as a link, such as [[Walt Disney World]].
					</template>
					<cdx-text-input
						v-model="name"
						:disabled="phase !== 'review'"
						placeholder="Alton Towers Resort"
					></cdx-text-input>
				</cdx-field>

				<cdx-field
					v-if="mode === 'new'"
					class="rb-field"
					:status="titleProblem ? 'error' : 'default'"
					:messages="{ error: titleProblem }"
				>
					<template #label>Template</template>
					<template #description>Each park page shows the box by naming this template.</template>
					<cdx-text-input
						v-model="templateTitle"
						:disabled="phase !== 'review'"
						placeholder="Template:Alton Towers Resort"
						@update:model-value="titleTouched = true"
					></cdx-text-input>
				</cdx-field>

				<div class="rb-field">
					<span class="rb-field__label">Parks in the box</span>
					<span class="rb-hint">
						In the order the box lists them. A label replaces the page title in the box,
						such as “Animal Kingdom” for Disney’s Animal Kingdom.
					</span>
					<ul v-if="rows.length" class="rb-parks">
						<li v-for="( row, i ) in rows" :key="row.id" class="rb-park">
							<div class="rb-park__line">
								<span class="rb-park__name">
									<a :href="pageUrl( row.target )" target="_blank" rel="noopener">{{ row.target }}</a>
									<span v-if="row.target === page" class="rb-hint"> (this page)</span>
								</span>
								<cdx-text-input
									v-model="row.display"
									class="rb-park__label"
									:disabled="phase !== 'review'"
									placeholder="Label (optional)"
									:aria-label="'Label for ' + row.target"
									@update:model-value="row.edited = true"
								></cdx-text-input>
								<span class="rb-park__tools">
									<cdx-button
										weight="quiet"
										:disabled="phase !== 'review' || i === 0"
										:aria-label="'Move ' + row.target + ' up'"
										@click="moveRow( i, -1 )"
									>↑</cdx-button>
									<cdx-button
										weight="quiet"
										:disabled="phase !== 'review' || i === rows.length - 1"
										:aria-label="'Move ' + row.target + ' down'"
										@click="moveRow( i, 1 )"
									>↓</cdx-button>
									<cdx-button
										weight="quiet"
										action="destructive"
										:disabled="phase !== 'review'"
										@click="removeRow( i )"
									>Remove</cdx-button>
								</span>
							</div>
							<div class="rb-park__plan">
								<cdx-checkbox
									v-if="planOf( row ).kind === 'add'"
									v-model="row.apply"
									:disabled="phase !== 'review'"
									class="rb-check"
								>Add the box to its page, under the infobox</cdx-checkbox>
								<span v-else class="rb-hint">{{ planText( planOf( row ) ) }}</span>
								<span class="rb-state" :class="stateClass( row.state )">{{ stateText( row.state, row.error ) }}</span>
							</div>
						</li>
					</ul>
					<cdx-lookup
						:key="lookupKey"
						v-model:selected="addSelected"
						class="rb-add"
						:menu-items="addItems"
						:menu-config="{ visibleItemLimit: 6 }"
						:disabled="phase !== 'review'"
						placeholder="Add a park"
						aria-label="Add a park"
						@input="onAddInput"
						@update:selected="onAddSelect"
					>
						<template #no-results>No parks found.</template>
					</cdx-lookup>
				</div>

				<div v-if="removed.length" class="rb-field">
					<span class="rb-field__label">Taken out of the list</span>
					<ul class="rb-parks">
						<li v-for="row in removed" :key="row.target" class="rb-park">
							<div class="rb-park__plan">
								<cdx-checkbox
									v-if="row.plan.kind === 'has'"
									v-model="row.st.apply"
									:disabled="phase !== 'review'"
									class="rb-check"
								>
									Take the box off
									<a :href="pageUrl( row.target )" target="_blank" rel="noopener">{{ row.target }}</a>
								</cdx-checkbox>
								<span v-else class="rb-hint">{{ row.target }}: its page doesn’t show the box.</span>
								<span class="rb-state" :class="stateClass( row.st.state )">{{ stateText( row.st.state, row.st.error ) }}</span>
							</div>
						</li>
					</ul>
				</div>

				<cdx-message v-if="rows.length === 1 && phase === 'review'" type="notice" :inline="true" class="rb-message">
					A resort box usually lists two or more parks.
				</cdx-message>

				<details class="rb-more">
					<summary class="rb-more__summary">Wikitext of {{ wrapperTitle || 'the template' }}</summary>
					<pre class="rb-code">{{ wrapperText }}</pre>
				</details>
			</template>

			<cdx-message v-if="runError" type="error" class="rb-message">{{ runError }}</cdx-message>

			<template v-if="phase === 'done'">
				<cdx-message v-if="!failed" type="success" class="rb-message">
					Done. {{ doneText }}
				</cdx-message>
				<cdx-message v-else type="warning" class="rb-message">
					{{ failed }} {{ failed === 1 ? 'page' : 'pages' }} couldn’t be changed, marked above.
					Add or remove the box on {{ failed === 1 ? 'it' : 'them' }} by hand.
				</cdx-message>
			</template>
		</template>
	</cdx-dialog>
</template>

<script>
// Makes a resort box, or edits one, and puts it on each park in it.
//
//   1. write the wrapper template ({{Alton Towers Resort}} and the like):
//      a {{Resort side box}} call naming the resort and its parks. Saving it
//      is what writes the Resorts Cargo rows (Module:Infobox/resort);
//   2. add {{Wrapper}} on the line after the infobox of every park in the list
//      whose page doesn't show it yet;
//   3. take it off any park that was taken out of the list;
//   4. purge the parks that already showed it, so they list the new set now
//      rather than when the job queue reaches them.
//
// Nothing runs until the reader presses the button, and each page edit is in
// front of them first, with a tickbox.
const { defineComponent, ref, reactive, computed, watch } = require( 'vue' );
const { CdxDialog, CdxMessage, CdxTextInput, CdxCheckbox, CdxButton, CdxField, CdxSelect, CdxLookup } =
	require( '@wikimedia/codex' );
const wt = require( './resort-box-wikitext.js' );

const api = new mw.Api();

const RATE_WAIT_MS = 30000;
const RATE_RETRIES = 4;
const PURGE_CHUNK = 10;
const TAG = ', with ResortBox';

function settle( jq ) {
	return new Promise( function ( resolve, reject ) {
		jq.then( resolve, function ( code, data ) { reject( { code: code, data: data } ); } );
	} );
}

function wait( ms ) {
	return new Promise( function ( r ) { setTimeout( r, ms ); } );
}

function chunks( list, size ) {
	const out = [];
	for ( let i = 0; i < list.length; i += size ) { out.push( list.slice( i, i + size ) ); }
	return out;
}

function withRetry( fn, onWait ) {
	const attempt = function ( n ) {
		return fn().catch( function ( err ) {
			if ( err && err.code === 'ratelimited' && n < RATE_RETRIES ) {
				if ( onWait ) { onWait( true ); }
				return wait( RATE_WAIT_MS ).then( function () {
					if ( onWait ) { onWait( false ); }
					return attempt( n + 1 );
				} );
			}
			throw err;
		} );
	};
	return attempt( 0 );
}

function errorText( err, what ) {
	const code = err && err.code;
	if ( code === 'assertuserfailed' || code === 'assertnameduserfailed' ) {
		return 'You’ve been signed out. Sign in again in another tab.';
	}
	if ( code === 'articleexists' ) { return 'A page with that title exists now. Pick another.'; }
	if ( code === 'editconflict' ) { return 'Someone edited it at the same moment. Try again.'; }
	if ( code === 'noinfobox' ) { return 'The park infobox has gone from the page. Add the box by hand.'; }
	if ( code === 'gone' ) { return 'The box isn’t on the page any more.'; }
	if ( code === 'nobox' ) { return 'The template no longer calls {{Resort side box}}. Edit it by hand.'; }
	const info = err && err.data && err.data.error && err.data.error.info;
	return 'Couldn’t ' + what + ( info ? ': ' + info : '.' );
}

// Park search, from the image wizard's module: parks with an article only.
function searchParks( q ) {
	const safe = String( q ).replace( /[|{}[\]<>=]/g, ' ' ).trim();
	if ( !safe ) { return Promise.resolve( [] ); }
	return settle( api.get( {
		action: 'parse',
		text: '{{#invoke:ImageSubjects|api|fn=searchParks|q=' + safe + '}}',
		contentmodel: 'wikitext',
		prop: 'text',
		disablelimitreport: true,
		formatversion: 2
	} ) ).then( function ( d ) {
		const html = d.parse && d.parse.text;
		const el = new DOMParser().parseFromString( html || '', 'text/html' ).querySelector( '.imagesubjects-data' );
		const data = el ? JSON.parse( el.textContent.trim() ) : {};
		return ( data.results || [] ).filter( function ( r ) { return r.article !== false && r.page; } );
	} );
}

module.exports = exports = defineComponent( {
	name: 'ResortBoxDialog',
	components: { CdxDialog, CdxMessage, CdxTextInput, CdxCheckbox, CdxButton, CdxField, CdxSelect, CdxLookup },

	setup() {
		const isOpen = ref( false );
		const loading = ref( true );
		const fatal = ref( '' );
		const page = ref( '' );
		const phase = ref( 'review' ); // review → running → done
		const runError = ref( '' );

		const resorts = ref( [] ); // { title, name, parks, text }
		const currentResort = ref( '' ); // the wrapper this page shows, or ''
		const mode = ref( 'new' );
		const chosen = ref( null );
		const name = ref( '' );
		const templateTitle = ref( '' );
		const titleTouched = ref( false );
		const exists = ref( {} );
		const rows = ref( [] );
		const original = ref( [] ); // the chosen resort's targets, as loaded
		const removedState = reactive( {} ); // target → { apply, state, error }
		const wrapperState = ref( '' );

		// Every page the dialog has looked at, by the title as typed:
		// { missing, resolved, text, wrappers: [ wrapper titles it transcludes ] }
		const info = reactive( {} );

		const addItems = ref( [] );
		const addSelected = ref( null );
		const lookupKey = ref( 0 );

		let openSeq = 0;
		let nextId = 1;
		let existsTimer = null;
		let searchTimer = null;
		let searchSeq = 0;
		let newDraft = null;

		const chosenResort = computed( function () {
			return resorts.value.filter( function ( r ) { return r.title === chosen.value; } )[ 0 ] || null;
		} );

		const resortItems = computed( function () {
			return resorts.value.map( function ( r ) {
				return {
					value: r.title,
					label: wt.plainName( r.name ) || wt.templateName( r.title ),
					description: r.parks.map( function ( p ) { return p.display || p.target; } ).join( ', ' )
				};
			} ).sort( function ( a, b ) { return a.label.localeCompare( b.label ); } );
		} );

		const wrapperTitle = computed( function () {
			if ( mode.value === 'existing' ) { return chosenResort.value ? chosenResort.value.title : ''; }
			const t = mw.Title.newFromText( templateTitle.value || '' );
			return t ? t.getPrefixedText() : '';
		} );

		const wrapperText = computed( function () {
			const base = mode.value === 'existing' && chosenResort.value ? chosenResort.value.text : null;
			return wt.writeWrapper( base, name.value.trim(), rows.value ) || '';
		} );

		// Changed means a different name or list, not a different layout: a
		// wrapper written "*[[A]]" isn't saved again just to become "* [[A]]".
		const wrapperChanged = computed( function () {
			if ( mode.value === 'new' || !chosenResort.value ) { return true; }
			const was = chosenResort.value;
			const now = wt.readWrapper( wrapperText.value );
			const key = function ( p ) { return p.target + '|' + p.display; };
			return !now || now.name !== was.name ||
				now.parks.map( key ).join( '\n' ) !== was.parks.map( key ).join( '\n' );
		} );

		const titleProblem = computed( function () {
			if ( mode.value !== 'new' ) { return ''; }
			const raw = templateTitle.value.trim();
			if ( !raw ) { return ''; }
			const t = mw.Title.newFromText( raw );
			if ( !t ) { return 'That isn’t a valid title.'; }
			if ( t.getNamespaceId() !== 10 ) { return 'It has to be a template: start it with “Template:”.'; }
			const full = t.getPrefixedText();
			if ( full === wt.SIDE_BOX_TITLE ) { return 'That’s the box itself. Give the resort its own template.'; }
			if ( resorts.value.some( function ( r ) { return r.title === full; } ) ) {
				return 'That resort has a box already. Choose it under “Existing resort”.';
			}
			if ( exists.value[ full ] ) { return 'A template with this title exists already.'; }
			return '';
		} );

		// What happens on one park's page, from what the wiki last said about it.
		function planOf( row ) {
			const got = info[ row.target ];
			if ( !got ) { return { kind: 'loading' }; }
			if ( got.missing ) { return { kind: 'missing' }; }
			const mine = wrapperTitle.value;
			if ( mine && got.wrappers.indexOf( mine ) !== -1 ) { return { kind: 'has' }; }
			const other = got.wrappers.filter( function ( w ) { return w !== mine; } )[ 0 ];
			if ( other ) { return { kind: 'other', other: other }; }
			const r = wt.insertBox( got.text, mine || templateTitle.value || 'X' );
			if ( r.error === 'has' ) { return { kind: 'has' }; }
			if ( r.error ) { return { kind: 'noinfobox' }; }
			return { kind: 'add' };
		}

		function planText( plan ) {
			switch ( plan.kind ) {
				case 'loading': return 'Reading its page…';
				case 'missing': return 'No page yet, so the box shows it as a red link.';
				case 'has': return 'Its page shows the box already.';
				case 'other': return 'Its page shows the ' + wt.templateName( plan.other ) + ' box. Left as it is.';
				case 'noinfobox': return 'Its page has no park infobox, so add the box by hand.';
			}
			return '';
		}

		const removed = computed( function () {
			if ( mode.value !== 'existing' ) { return []; }
			const now = rows.value.map( function ( r ) { return r.target; } );
			return original.value.filter( function ( t ) {
				return t && now.indexOf( t ) === -1 && removedState[ t ];
			} ).map( function ( t ) {
				const got = info[ t ];
				const has = !!got && !got.missing && got.wrappers.indexOf( wrapperTitle.value ) !== -1;
				// The state object is the reactive one, so the tickbox and the run
				// both write to it.
				return { target: t, plan: { kind: has ? 'has' : 'none' }, st: removedState[ t ] };
			} );
		} );

		const toAdd = computed( function () {
			return rows.value.filter( function ( r ) { return r.apply && planOf( r ).kind === 'add'; } );
		} );
		const toRemove = computed( function () {
			return removed.value.filter( function ( r ) { return r.st.apply && r.plan.kind === 'has'; } );
		} );

		const failed = computed( function () {
			return rows.value.concat( removed.value.map( function ( r ) { return r.st; } ) )
				.filter( function ( r ) { return r.state === 'failed'; } ).length +
				( wrapperState.value === 'failed' ? 1 : 0 );
		} );

		const stillReading = computed( function () {
			return rows.value.some( function ( r ) { return !info[ r.target ]; } ) ||
				( mode.value === 'new' && !!wrapperTitle.value && !( wrapperTitle.value in exists.value ) );
		} );

		const ready = computed( function () {
			if ( phase.value !== 'review' || loading.value || fatal.value ) { return false; }
			if ( mode.value === 'existing' && !chosenResort.value ) { return false; }
			if ( !name.value.trim() || !rows.value.length || stillReading.value ) { return false; }
			if ( mode.value === 'new' && ( !wrapperTitle.value || titleProblem.value ) ) { return false; }
			return wrapperChanged.value || toAdd.value.length > 0 || toRemove.value.length > 0;
		} );

		const primaryAction = computed( function () {
			if ( phase.value === 'done' ) { return { label: 'Close', actionType: 'progressive' }; }
			let label = mode.value === 'new' ? 'Create the box' : 'Save';
			if ( phase.value === 'running' ) { label = 'Working…'; }
			if ( phase.value === 'review' && mode.value === 'existing' && chosenResort.value && !loading.value &&
				!stillReading.value && !wrapperChanged.value && !toAdd.value.length && !toRemove.value.length ) {
				label = 'Nothing to change';
			}
			return { label: label, actionType: 'progressive', disabled: !ready.value && phase.value !== 'done' };
		} );

		const defaultAction = computed( function () {
			if ( phase.value === 'done' ) {
				return wrapperState.value === 'done' ? { label: 'View the template' } : { label: 'Close' };
			}
			return { label: 'Cancel', disabled: phase.value === 'running' };
		} );

		const doneText = computed( function () {
			const added = rows.value.filter( function ( r ) { return r.state === 'done'; } ).length;
			const off = removed.value.filter( function ( r ) { return r.st.state === 'done'; } ).length;
			const said = [];
			if ( wrapperState.value === 'done' ) {
				said.push( ( mode.value === 'new' ? 'Created ' : 'Saved ' ) + wrapperTitle.value + '.' );
			}
			if ( added ) { said.push( 'Added the box to ' + added + ( added === 1 ? ' park.' : ' parks.' ) ); }
			if ( off ) { said.push( 'Took it off ' + off + ( off === 1 ? ' park.' : ' parks.' ) ); }
			return said.join( ' ' );
		} );

		// ── reading ──────────────────────────────────────────────────────────

		function embeddedIn() {
			const out = [];
			const more = function ( cont ) {
				return settle( api.get( Object.assign( {
					action: 'query', list: 'embeddedin', eititle: wt.SIDE_BOX_TITLE, einamespace: 10,
					eilimit: 'max', formatversion: 2
				}, cont || {} ) ) ).then( function ( d ) {
					Array.prototype.push.apply( out, ( d.query && d.query.embeddedin ) || [] );
					return d.continue ? more( d.continue ) : out;
				} );
			};
			return more();
		}

		function contents( ids ) {
			const map = {};
			return chunks( ids, 50 ).reduce( function ( p, chunk ) {
				return p.then( function () {
					return settle( api.get( {
						action: 'query', pageids: chunk.join( '|' ), prop: 'revisions',
						rvprop: 'content', rvslots: 'main', formatversion: 2
					} ) ).then( function ( d ) {
						( ( d.query && d.query.pages ) || [] ).forEach( function ( pg ) {
							const rev = pg.revisions && pg.revisions[ 0 ];
							map[ pg.title ] = rev && rev.slots && rev.slots.main ? rev.slots.main.content : '';
						} );
					} );
				} );
			}, Promise.resolve() ).then( function () { return map; } );
		}

		// Wikitext and transcluded templates of each title, redirects followed.
		function loadInfo( titles ) {
			const todo = titles.map( wt.normTitle ).filter( function ( t, i, all ) {
				return t && !( t in info ) && all.indexOf( t ) === i;
			} );
			if ( !todo.length ) { return Promise.resolve(); }
			const known = {};
			resorts.value.forEach( function ( r ) { known[ r.title ] = true; } );
			return chunks( todo, 50 ).reduce( function ( p, chunk ) {
				return p.then( function () {
					const base = { action: 'query', titles: chunk.join( '|' ), redirects: 1, formatversion: 2 };
					const tpls = {};
					const moreTpl = function ( cont ) {
						return settle( api.get( Object.assign( {}, base, {
							prop: 'templates', tlnamespace: 10, tllimit: 'max'
						}, cont || {} ) ) ).then( function ( d ) {
							( ( d.query && d.query.pages ) || [] ).forEach( function ( pg ) {
								tpls[ pg.title ] = ( tpls[ pg.title ] || [] ).concat(
									( pg.templates || [] ).map( function ( t ) { return t.title; } ) );
							} );
							return d.continue ? moreTpl( d.continue ) : null;
						} );
					};
					return Promise.all( [
						settle( api.get( Object.assign( {}, base, {
							prop: 'revisions', rvprop: 'content', rvslots: 'main'
						} ) ) ),
						moreTpl()
					] ).then( function ( got ) {
						const q = got[ 0 ].query || {};
						const via = {};
						( q.normalized || [] ).forEach( function ( n ) { via[ n.to ] = n.from; } );
						const resolvedFrom = {};
						( q.redirects || [] ).forEach( function ( r ) { resolvedFrom[ r.from ] = r.to; } );
						const byTitle = {};
						( q.pages || [] ).forEach( function ( pg ) { byTitle[ pg.title ] = pg; } );
						chunk.forEach( function ( t ) {
							const resolved = resolvedFrom[ t ] || t;
							const pg = byTitle[ resolved ];
							if ( !pg || pg.missing || pg.invalid ) {
								info[ t ] = { missing: true, resolved: resolved, text: '', wrappers: [] };
								return;
							}
							const rev = pg.revisions && pg.revisions[ 0 ];
							info[ t ] = {
								missing: false,
								resolved: resolved,
								text: rev && rev.slots && rev.slots.main ? rev.slots.main.content : '',
								wrappers: ( tpls[ resolved ] || [] ).filter( function ( w ) { return known[ w ]; } )
							};
						} );
					} );
				} );
			}, Promise.resolve() );
		}

		function makeRow( target, display, raw ) {
			return reactive( {
				id: nextId++,
				target: wt.normTitle( target ),
				display: display || '',
				raw: raw || '',
				edited: !raw,
				apply: true,
				state: '',
				error: ''
			} );
		}

		function loadResort( title ) {
			const r = resorts.value.filter( function ( x ) { return x.title === title; } )[ 0 ];
			if ( !r ) { rows.value = []; original.value = []; return; }
			name.value = r.name;
			Object.keys( removedState ).forEach( function ( k ) { delete removedState[ k ]; } );
			const list = r.parks.filter( function ( p ) { return p.target || p.display; } ).map( function ( p ) {
				return makeRow( p.target, p.display, p.raw );
			} );
			original.value = list.map( function ( row ) { return row.target; } );
			// Opened from a park the box doesn't list yet: it's why they're here.
			if ( list.every( function ( row ) { return row.target !== page.value; } ) ) {
				list.push( makeRow( page.value ) );
			}
			rows.value = list;
			loadInfo( original.value.concat( [ page.value ] ) );
		}

		function setMode( m ) {
			if ( m === mode.value || phase.value !== 'review' ) { return; }
			if ( mode.value === 'new' ) {
				newDraft = { name: name.value, templateTitle: templateTitle.value, titleTouched: titleTouched.value, rows: rows.value };
			}
			mode.value = m;
			if ( m === 'new' ) {
				const d = newDraft || { name: '', templateTitle: '', titleTouched: false, rows: [ makeRow( page.value ) ] };
				name.value = d.name;
				templateTitle.value = d.templateTitle;
				titleTouched.value = d.titleTouched;
				rows.value = d.rows;
				original.value = [];
			} else if ( chosen.value ) {
				loadResort( chosen.value );
			} else {
				rows.value = [];
				original.value = [];
				name.value = '';
			}
		}

		watch( chosen, function ( title ) {
			if ( mode.value === 'existing' && title ) { loadResort( title ); }
		} );

		// The template's title follows the name until it's typed into.
		watch( name, function ( value ) {
			if ( mode.value === 'new' && !titleTouched.value ) {
				templateTitle.value = wt.suggestTemplateTitle( value );
			}
		} );

		watch( wrapperTitle, function ( t ) {
			clearTimeout( existsTimer );
			if ( mode.value !== 'new' || !t || t in exists.value ) { return; }
			existsTimer = setTimeout( function () {
				settle( api.get( { action: 'query', titles: t, formatversion: 2 } ) ).then( function ( d ) {
					const pg = d.query && d.query.pages && d.query.pages[ 0 ];
					const next = Object.assign( {}, exists.value );
					next[ t ] = !!pg && !pg.missing && !pg.invalid;
					exists.value = next;
				} ).catch( function () {} );
			}, 350 );
		} );

		function open( payload ) {
			const seq = ++openSeq;
			isOpen.value = true;
			loading.value = true;
			fatal.value = '';
			runError.value = '';
			phase.value = 'review';
			page.value = wt.normTitle( payload.page );
			resorts.value = [];
			currentResort.value = '';
			chosen.value = null;
			name.value = '';
			templateTitle.value = '';
			titleTouched.value = false;
			exists.value = {};
			rows.value = [];
			original.value = [];
			wrapperState.value = '';
			newDraft = null;
			Object.keys( info ).forEach( function ( k ) { delete info[ k ]; } );
			Object.keys( removedState ).forEach( function ( k ) { delete removedState[ k ]; } );

			embeddedIn().then( function ( list ) {
				const wrappers = list.filter( function ( p ) { return p.ns === 10 && p.title.indexOf( wt.SIDE_BOX_TITLE ) !== 0; } );
				return contents( wrappers.map( function ( p ) { return p.pageid; } ) );
			} ).then( function ( texts ) {
				if ( seq !== openSeq ) { return; }
				resorts.value = Object.keys( texts ).map( function ( title ) {
					const w = wt.readWrapper( texts[ title ] );
					return w && { title: title, name: w.name, parks: w.parks, text: texts[ title ] };
				} ).filter( Boolean );
				return loadInfo( [ page.value ] );
			} ).then( function () {
				if ( seq !== openSeq ) { return; }
				const here = info[ page.value ];
				const shown = here && here.wrappers[ 0 ];
				// A box that lists this park, though its page doesn't show it yet.
				const listing = resorts.value.filter( function ( r ) {
					return r.parks.some( function ( p ) { return p.target === page.value; } );
				} )[ 0 ];
				currentResort.value = shown || '';
				loading.value = false;
				if ( shown || listing ) {
					mode.value = 'existing';
					chosen.value = shown || listing.title;
				} else {
					mode.value = 'new';
					rows.value = [ makeRow( page.value ) ];
				}
			} ).catch( function () {
				if ( seq !== openSeq ) { return; }
				loading.value = false;
				fatal.value = 'Something went wrong reading the resort boxes. Check your connection and try again.';
			} );
		}

		// ── the list ─────────────────────────────────────────────────────────

		function moveRow( i, by ) {
			const list = rows.value.slice();
			const j = i + by;
			if ( j < 0 || j >= list.length ) { return; }
			const row = list[ i ];
			list[ i ] = list[ j ];
			list[ j ] = row;
			rows.value = list;
		}

		function removeRow( i ) {
			const list = rows.value.slice();
			const gone = list.splice( i, 1 )[ 0 ];
			if ( original.value.indexOf( gone.target ) !== -1 ) {
				removedState[ gone.target ] = { apply: true, state: '', error: '' };
			}
			rows.value = list;
		}

		function onAddInput( value ) {
			const q = String( value || '' ).trim();
			clearTimeout( searchTimer );
			if ( !q ) { addItems.value = []; return; }
			const mine = ++searchSeq;
			searchTimer = setTimeout( function () {
				searchParks( q ).then( function ( results ) {
					if ( mine !== searchSeq ) { return; }
					const have = rows.value.map( function ( r ) { return r.target; } );
					addItems.value = results.filter( function ( r ) { return have.indexOf( r.page ) === -1; } )
						.map( function ( r ) {
							return {
								value: r.page,
								label: r.page,
								description: [ r.location, r.state, r.country ].filter( Boolean ).join( ', ' )
							};
						} );
				} ).catch( function () { if ( mine === searchSeq ) { addItems.value = []; } } );
			}, 200 );
		}

		function onAddSelect( value ) {
			if ( !value ) { return; }
			const t = wt.normTitle( value );
			if ( rows.value.every( function ( r ) { return r.target !== t; } ) ) {
				// A park taken out and put back is the row it was, untouched.
				const back = mode.value === 'existing' && chosenResort.value &&
					chosenResort.value.parks.filter( function ( p ) { return p.target === t; } )[ 0 ];
				rows.value = rows.value.concat( [ back ? makeRow( back.target, back.display, back.raw ) : makeRow( t ) ] );
				loadInfo( [ t ] );
			}
			addSelected.value = null;
			addItems.value = [];
			lookupKey.value++;
		}

		// ── running ──────────────────────────────────────────────────────────

		function parkWords() {
			return rows.value.map( function ( r ) { return r.target; } ).join( ', ' );
		}

		function saveWrapper() {
			const title = wrapperTitle.value;
			const resortName = name.value.trim();
			const list = rows.value;
			if ( mode.value === 'new' ) {
				return settle( api.postWithEditToken( {
					action: 'edit', title: title, text: wt.writeWrapper( null, resortName, list ),
					createonly: 1, assert: 'user', formatversion: 2,
					summary: 'New resort box for ' + wt.plainName( resortName ) + ': ' + parkWords() + TAG
				} ) );
			}
			return settle( api.edit( title, function ( rev ) {
				const text = wt.writeWrapper( rev.content, resortName, list );
				if ( text === null ) { return $.Deferred().reject( 'nobox' ).promise(); }
				return { text: text, summary: 'Resort box: ' + parkWords() + TAG, assert: 'user' };
			} ) );
		}

		// `st` takes the run state: the row itself, or a removed park's state.
		function editPage( target, st, makeText, summary ) {
			const got = info[ target ];
			const title = ( got && got.resolved ) || target;
			return withRetry( function () {
				return settle( api.edit( title, function ( rev ) {
					const r = makeText( rev.content );
					if ( r.error ) { return $.Deferred().reject( r.error ).promise(); }
					return { text: r.text, summary: summary, assert: 'user', watchlist: 'nochange' };
				} ) );
			}, function ( waiting ) { st.state = waiting ? 'waiting' : 'working'; } ).then( function () {
				st.state = 'done';
			}, function ( err ) {
				st.state = 'failed';
				st.error = errorText( err, 'edit it' );
			} );
		}

		function purge( titles ) {
			return chunks( titles, PURGE_CHUNK ).reduce( function ( p, chunk ) {
				return p.then( function () {
					return withRetry( function () {
						return settle( api.post( {
							action: 'purge', titles: chunk.join( '|' ), forcelinkupdate: 1, formatversion: 2
						} ) );
					} ).catch( function () {} );
				} );
			}, Promise.resolve() );
		}

		function run() {
			if ( !ready.value ) { return; }
			const box = wt.templateName( wrapperTitle.value );
			const label = wt.plainName( name.value.trim() ) || box;
			const adds = toAdd.value.slice();
			const offs = toRemove.value.slice();
			const already = rows.value.filter( function ( r ) { return planOf( r ).kind === 'has'; } )
				.map( function ( r ) { return info[ r.target ].resolved; } );
			phase.value = 'running';
			runError.value = '';

			const first = wrapperChanged.value ? saveWrapper() : Promise.resolve( null );
			if ( wrapperChanged.value ) { wrapperState.value = 'working'; }
			first.then( function () {
				if ( wrapperChanged.value ) { wrapperState.value = 'done'; }
				return adds.reduce( function ( chain, row ) {
					return chain.then( function () {
						row.state = 'working';
						return editPage( row.target, row, function ( text ) { return wt.insertBox( text, box ); },
							'Add the [[Template:' + box + '|' + label + ']] resort box' + TAG );
					} );
				}, Promise.resolve() ).then( function () {
					return offs.reduce( function ( chain, row ) {
						return chain.then( function () {
							row.st.state = 'working';
							return editPage( row.target, row.st, function ( text ) {
								const out = wt.removeBox( text, box );
								return out === null ? { error: 'gone' } : { text: out };
							}, 'Remove the ' + label + ' resort box: this park is no longer in its list' + TAG );
						} );
					}, Promise.resolve() );
				} ).then( function () {
					return purge( already );
				} ).then( function () {
					phase.value = 'done';
				} );
			}, function ( err ) {
				// Nothing has changed yet: back to the form.
				wrapperState.value = '';
				phase.value = 'review';
				runError.value = errorText( err, 'save ' + box );
				if ( err && err.code === 'articleexists' ) {
					const next = Object.assign( {}, exists.value );
					next[ wrapperTitle.value ] = true;
					exists.value = next;
				}
			} );
		}

		// ── display ──────────────────────────────────────────────────────────

		const STATE_TEXT = { working: 'Working…', waiting: 'Waiting for the wiki’s limit…', done: 'Done', failed: 'Failed' };

		function stateText( state, error ) {
			if ( state === 'failed' && error ) { return error; }
			return STATE_TEXT[ state ] || '';
		}

		function stateClass( state ) {
			return state ? 'rb-state--' + state : '';
		}

		function pageUrl( title ) {
			return mw.util.getUrl( title );
		}

		function close() {
			if ( phase.value === 'running' ) { return; }
			openSeq++;
			clearTimeout( existsTimer );
			clearTimeout( searchTimer );
			isOpen.value = false;
			// This page shows the new box now.
			if ( phase.value === 'done' ) { window.location.reload(); }
		}

		function onPrimary() {
			if ( phase.value === 'done' ) { close(); return; }
			run();
		}

		function onDefault() {
			if ( phase.value === 'done' && wrapperState.value === 'done' ) {
				window.location.href = mw.util.getUrl( wrapperTitle.value );
				return;
			}
			close();
		}

		function onToggle( value ) {
			if ( !value ) { close(); }
		}

		return {
			isOpen, loading, fatal, page, phase, runError,
			resorts, resortItems, currentResort, mode, chosen, chosenResort,
			name, templateTitle, titleTouched, titleProblem,
			rows, removed, wrapperTitle, wrapperText, wrapperState, failed, doneText,
			addItems, addSelected, lookupKey,
			primaryAction, defaultAction, ready, toAdd, toRemove,
			planOf, planText, stateText, stateClass, pageUrl,
			open, setMode, moveRow, removeRow, onAddInput, onAddSelect, onPrimary, onDefault, onToggle
		};
	}
} );
</script>
