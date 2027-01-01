<template>
	<div class="ac">
		<p class="ac-intro">
			Answer a few questions and we’ll open the editor with the right infobox for your article.
		</p>

		<!-- Answered steps collapse to one line each, with a way back. -->
		<div v-if="kind" class="ac-answers">
			<p class="ac-answer">
				<span class="ac-answer__q">What are you writing about?</span>
				<strong class="ac-answer__a">{{ kind.label }}</strong>
				<button type="button" class="ac-linkbtn" @click="changeKind">Change</button>
			</p>
			<p v-if="kind.options.length && opt" class="ac-answer">
				<span class="ac-answer__q">{{ kind.question }}</span>
				<strong class="ac-answer__a">{{ opt.label }}</strong>
				<button type="button" class="ac-linkbtn" @click="changeOption">Change</button>
			</p>
		</div>

		<section v-if="!kind" class="ac-step">
			<h2 ref="stepHeading" class="ac-question" tabindex="-1">What are you writing about?</h2>
			<ul class="ac-list">
				<li v-for="k in kinds" :key="k.id">
					<button type="button" class="ac-option" @click="pickKind( k )">
						<span class="ac-option__text">
							<span class="ac-option__label">{{ k.label }}</span>
							<span class="ac-option__desc">{{ k.desc }}</span>
						</span>
						<svg class="ac-option__chevron" aria-hidden="true" width="20" height="20" viewBox="0 0 24 24"><path d="M9 6l6 6-6 6"></path></svg>
					</button>
				</li>
			</ul>
		</section>

		<section v-else-if="!opt" class="ac-step">
			<h2 ref="stepHeading" class="ac-question" tabindex="-1">{{ kind.question }}</h2>
			<ul class="ac-list">
				<li v-for="o in kind.options" :key="o.id">
					<button type="button" class="ac-option" @click="pickOption( o )">
						<span v-if="o.type" class="ac-option__swatch" :class="'ac-option__swatch--' + o.type" aria-hidden="true"></span>
						<span class="ac-option__text">
							<span class="ac-option__label">{{ o.label }}</span>
							<span class="ac-option__desc">{{ o.desc }}</span>
						</span>
						<svg class="ac-option__chevron" aria-hidden="true" width="20" height="20" viewBox="0 0 24 24"><path d="M9 6l6 6-6 6"></path></svg>
					</button>
				</li>
			</ul>
		</section>

		<section v-else class="ac-step ac-step--form">
			<!-- Park, for attractions. An existing park fills in where it is. -->
			<div v-if="isAttraction" class="ac-field">
				<label id="ac-park-label" class="ac-question" for="ac-park">Which park is it at?</label>
				<template v-if="!park">
					<cdx-lookup
						ref="parkLookup"
						v-model:selected="parkSelected"
						:menu-items="parkItems"
						:menu-config="{ visibleItemLimit: 7 }"
						id="ac-park"
						aria-labelledby="ac-park-label"
						placeholder="Start typing the park’s name"
						@input="onParkInput"
						@update:selected="onParkSelect"
					>
						<template #no-results>No parks found.</template>
					</cdx-lookup>
					<p class="ac-alt">
						Not at a park?
						<button type="button" class="ac-linkbtn" @click="setPlace( 'travelling' )">It travels</button>
						<span aria-hidden="true">·</span>
						<button type="button" class="ac-linkbtn" @click="setPlace( 'standalone' )">It isn’t at a park</button>
					</p>
				</template>
				<div v-else class="ac-resolved">
					<cdx-icon :icon="icons.cdxIconCheck" class="ac-resolved__tick"></cdx-icon>
					<span class="ac-resolved__name">{{ parkLabel }}</span>
					<button type="button" class="ac-linkbtn" @click="clearPark">Change</button>
				</div>
				<p v-if="parkNote" class="ac-hint">{{ parkNote }}</p>
				<dl v-if="parkRows.length" class="ac-prefill">
					<template v-for="r in parkRows" :key="r.label">
						<dt>{{ r.label }}</dt>
						<dd>{{ r.value }}</dd>
					</template>
				</dl>
			</div>

			<div class="ac-field">
				<label class="ac-question" for="ac-name">{{ opt.nameQuestion }}</label>
				<cdx-text-input
					ref="nameInput"
					v-model="name"
					id="ac-name"
					autocomplete="off"
					:placeholder="isProduct ? 'For example, Junior Coaster' : ''"
				></cdx-text-input>
				<p v-if="opt.help" class="ac-hint">{{ opt.help }}</p>
			</div>

			<template v-if="isProduct">
				<div class="ac-field">
					<label id="ac-maker-label" class="ac-subquestion" for="ac-maker">Who makes it?</label>
					<cdx-lookup
						v-if="!makerChosen"
						v-model:selected="makerSelected"
						:menu-items="makerItems"
						:menu-config="{ visibleItemLimit: 7 }"
						id="ac-maker"
						aria-labelledby="ac-maker-label"
						placeholder="Start typing the manufacturer’s name"
						@input="onMakerInput"
						@update:selected="onMakerSelect"
					>
						<template #no-results>No manufacturers found.</template>
					</cdx-lookup>
					<div v-else class="ac-resolved">
						<cdx-icon :icon="icons.cdxIconCheck" class="ac-resolved__tick"></cdx-icon>
						<span class="ac-resolved__name">{{ makerChosen.name }}<span v-if="makerChosen.custom" class="ac-resolved__note"> (no article yet)</span></span>
						<button type="button" class="ac-linkbtn" @click="clearMaker">Change</button>
					</div>
				</div>

				<div class="ac-field">
					<span id="ac-sizes-label" class="ac-subquestion">Does it come in more than one size?</span>
					<div class="t-segmented ac-sizes" role="group" aria-labelledby="ac-sizes-label">
						<button type="button" class="t-segmented__option" :aria-pressed="sizes === 'one' ? 'true' : 'false'" @click="sizes = 'one'">No</button>
						<button type="button" class="t-segmented__option" :aria-pressed="sizes === 'several' ? 'true' : 'false'" @click="sizes = 'several'">Yes</button>
					</div>
					<p class="ac-hint">
						Like Zamperla’s Disk’O and Mega Disk’O. Choose yes and you’ll add each size’s
						specifications separately.
					</p>
				</div>

				<p v-if="pageTitle && verdict.state === 'free'" class="ac-titleline">
					The page will be called <strong>{{ pageTitle }}</strong>.
				</p>
			</template>

			<div v-if="verdict.state === 'taken' || verdict.state === 'needsQualifier'" class="ac-check" role="status">
				<cdx-icon :icon="icons.cdxIconAlert" class="ac-check__icon ac-check__icon--warn"></cdx-icon>
				<div class="ac-check__body">
					<p v-if="verdict.state === 'taken'">
						There’s already a page called <strong>{{ verdict.exact }}</strong>.
						If it’s the same {{ noun }}, <a :href="pageHref( verdict.open )">open {{ verdict.open }}</a> and add to it.
					</p>
					<!-- A disambiguation page lists itself from Cargo: never send the reader there. -->
					<p v-else-if="verdict.reason === 'disambig'">
						Several pages are already called <strong>{{ verdict.exact }}</strong>, so yours needs {{ needs }}.
					</p>
					<p v-else-if="verdict.reason === 'exists'">
						There’s already a page called <strong>{{ verdict.exact }}</strong>, so yours needs {{ needs }}.
					</p>
					<p v-else>
						{{ verdict.count >= 50 ? '50 or more' : verdict.count }} {{ verdict.count === 1 ? 'page is' : 'pages are' }}
						already called <strong>{{ bare }} (…)</strong>, so yours needs {{ needs }} too.
					</p>

					<template v-if="verdict.suggestionTaken">
						<p>
							There’s already a page called <strong>{{ verdict.suggestion }}</strong>.
							If it’s the same {{ noun }}, <a :href="pageHref( verdict.suggestion )">open {{ verdict.suggestion }}</a> and add to it.
						</p>
					</template>
					<template v-else-if="verdict.suggestion">
						<p v-if="verdict.state === 'taken'" class="ac-hint">If yours is a different attraction, add the park in brackets.</p>
						<p><button type="button" class="ac-secondary" @click="useSuggestion">Use {{ verdict.suggestion }}</button></p>
					</template>
					<p v-else-if="verdict.state === 'taken' && !verdict.yearExample" class="ac-hint">
						If yours is a different {{ noun }}, add something in brackets that tells them apart.
					</p>
					<p v-if="verdict.yearExample" class="ac-hint">
						If yours is a different {{ noun }} at the same park, add the year it opened:
						<strong>{{ verdict.yearExample }}</strong>
					</p>
				</div>
			</div>
			<div v-else-if="verdict.state === 'invalid'" class="ac-check" role="status">
				<cdx-icon :icon="icons.cdxIconAlert" class="ac-check__icon ac-check__icon--warn"></cdx-icon>
				<p class="ac-check__body">
					A page title can’t contain any of these characters: # &lt; &gt; [ ] | { }. Remove them and try again.
				</p>
			</div>
			<div v-else-if="verdict.state === 'free' && !isProduct" class="ac-check ac-check--quiet" role="status">
				<cdx-icon :icon="icons.cdxIconCheck" class="ac-check__icon"></cdx-icon>
				<p class="ac-check__body">No page has this name yet.</p>
			</div>

			<div class="ac-actions">
				<a
					v-if="canCreate"
					class="cdx-button cdx-button--fake-button cdx-button--fake-button--enabled cdx-button--action-progressive cdx-button--weight-primary cdx-button--size-large"
					:href="editHref"
				>Create article</a>
				<span
					v-else
					class="cdx-button cdx-button--fake-button cdx-button--fake-button--disabled cdx-button--action-progressive cdx-button--weight-primary cdx-button--size-large"
					aria-disabled="true"
				>Create article</span>
				<span v-if="missing" class="ac-hint">{{ missing }}</span>
			</div>
		</section>

		<p class="ac-help">
			Not sure what to choose? Read <a :href="pageHref( 'Help:Creating a page' )">Help:Creating a page</a>.
		</p>
	</div>
</template>

<script>
const { defineComponent, ref, computed, watch, nextTick } = require( 'vue' );
const { CdxLookup, CdxTextInput, CdxIcon } = require( '@wikimedia/codex' );
const icons = require( './icons.json' );
const cat = require( './article-creator-catalogue.js' );
const api = require( './article-creator-api.js' );

// 'visual' opens VisualEditor, as the old InputBoxes did (useve=true);
// 'source' opens the wikitext editor. One switch, because a preload link has
// to commit to one editor (DR-008 §2.7).
const EDITOR = 'visual';

// Typing is debounced; a click never is (DR-007).
const DEBOUNCE_MS = 250;

// Marks the "use what you typed" item, so it can never equal a real title.
const CUSTOM = '\u0000custom:';

function place( r ) {
	return [ r.location, r.state, r.country ].filter( Boolean ).join( ', ' );
}

module.exports = exports = defineComponent( {
	name: 'ArticleCreator',
	components: { CdxLookup, CdxTextInput, CdxIcon },

	props: {
		startKind: { type: String, default: '' },
		startOption: { type: String, default: '' }
	},

	setup( props ) {
		const kindId = ref( cat.findKind( props.startKind ) ? props.startKind : '' );
		const optionId = ref( cat.target( props.startKind, props.startOption ) ? props.startOption : '' );
		const name = ref( '' );
		const sizes = ref( 'one' );

		const stepHeading = ref( null );
		const nameInput = ref( null );
		const parkLookup = ref( null );

		const kind = computed( function () { return cat.findKind( kindId.value ); } );
		const opt = computed( function () { return cat.target( kindId.value, optionId.value ); } );
		const isAttraction = computed( function () { return !!opt.value && opt.value.family === 'attraction'; } );
		const isProduct = computed( function () { return !!opt.value && opt.value.family === 'product'; } );

		function focusInput( component ) {
			const el = component && component.$el && component.$el.querySelector( 'input' );
			if ( el ) { el.focus(); }
		}
		// The step that just appeared takes focus, since the one the reader was
		// in has gone.
		function focusStep() {
			nextTick( function () {
				if ( stepHeading.value ) {
					stepHeading.value.focus();
				} else if ( isAttraction.value ) {
					focusInput( parkLookup.value );
				} else {
					focusInput( nameInput.value );
				}
			} );
		}

		function pickKind( k ) {
			kindId.value = k.id;
			optionId.value = '';
			focusStep();
		}
		function pickOption( o ) {
			optionId.value = o.id;
			focusStep();
		}
		function changeKind() {
			kindId.value = '';
			optionId.value = '';
			focusStep();
		}
		function changeOption() {
			optionId.value = '';
			focusStep();
		}

		// ---- Park -------------------------------------------------------------
		const park = ref( null );
		const parkSelected = ref( null );
		const parkItems = ref( [] );
		let parkRows = {};
		let parkTimer = null, parkSeq = 0, parkText = '';

		function onParkInput( value ) {
			parkText = String( value || '' ).trim();
			if ( parkTimer ) { clearTimeout( parkTimer ); }
			const mine = ++parkSeq;
			if ( !parkText ) { parkItems.value = []; return; }
			const q = parkText;
			parkTimer = setTimeout( function () {
				api.searchParks( q ).catch( function () { return []; } ).then( function ( results ) {
					if ( mine !== parkSeq ) { return; }
					parkRows = {};
					const items = results.slice( 0, 12 ).map( function ( r ) {
						parkRows[ r.page ] = r;
						const where = place( r );
						let desc = r.article ? where : [ 'No article yet', where ].filter( Boolean ).join( ' · ' );
						if ( r.formerName ) { desc = 'Formerly ' + r.formerName + ( desc ? ' · ' + desc : '' ); }
						return { value: r.page, label: r.page, description: desc };
					} );
					const low = q.toLowerCase();
					if ( !results.some( function ( r ) { return r.page.toLowerCase() === low; } ) ) {
						items.push( { value: CUSTOM + q, label: 'Use “' + q + '”', description: 'There’s no article for this park yet' } );
					}
					parkItems.value = items;
				} );
			}, DEBOUNCE_MS );
		}
		function onParkSelect( value ) {
			if ( !value ) { return; }
			parkSelected.value = null;
			if ( value.indexOf( CUSTOM ) === 0 ) {
				park.value = { kind: 'custom', page: value.slice( CUSTOM.length ) };
			} else {
				const r = parkRows[ value ] || { page: value };
				park.value = {
					kind: r.article ? 'existing' : 'redlink',
					page: r.page, location: r.location, state: r.state, country: r.country
				};
			}
			// The lookup has gone; the next thing to answer is the name.
			nextTick( function () { focusInput( nameInput.value ); } );
		}
		function setPlace( kindOfPlace ) {
			park.value = { kind: kindOfPlace };
			nextTick( function () { focusInput( nameInput.value ); } );
		}
		function clearPark() {
			park.value = null;
			parkItems.value = [];
			parkText = '';
			nextTick( function () { focusInput( parkLookup.value ); } );
		}

		const parkLabel = computed( function () {
			const p = park.value;
			if ( !p ) { return ''; }
			if ( p.kind === 'travelling' ) { return 'It travels'; }
			if ( p.kind === 'standalone' ) { return 'It isn’t at a park'; }
			return p.page;
		} );
		const parkRowsShown = computed( function () {
			const p = park.value;
			if ( !p || p.kind === 'custom' || p.kind === 'travelling' || p.kind === 'standalone' ) { return []; }
			const rows = cat.prefillRows( p );
			// A red-link park whose attractions say nothing about where it is.
			return rows.length > 1 ? rows : [];
		} );
		const parkNote = computed( function () {
			const p = park.value;
			if ( !p ) { return ''; }
			switch ( p.kind ) {
				case 'existing':
					return 'From the ' + p.page + ' article, we’ll fill in:';
				case 'redlink':
					return parkRowsShown.value.length ?
						'There’s no article for ' + p.page + ' yet. From its other attractions, we’ll fill in:' :
						'There’s no article for ' + p.page + ' yet. We’ll put the name in the infobox, and you can add where it is.';
				case 'custom':
					return 'There’s no article for ' + p.page + ' yet. We’ll put the name in the infobox, and you can add where it is.';
				case 'travelling':
					return 'We’ll mark it as travelling. You can add who owns it in the infobox.';
				default:
					return 'We’ll mark it as standalone. Add where it is in the infobox.';
			}
		} );

		// ---- Manufacturer -----------------------------------------------------
		const makerChosen = ref( null );
		const makerSelected = ref( null );
		const makerItems = ref( [] );
		let makerSeq = 0;

		function onMakerInput( value ) {
			const q = String( value || '' ).trim();
			const mine = ++makerSeq;
			if ( !q ) { makerItems.value = []; return; }
			// The list is read once and matched here, so there is nothing to debounce.
			api.manufacturers().then( function ( list ) {
				if ( mine !== makerSeq ) { return; }
				const hits = cat.rankByName( list, q, 8 );
				const items = hits.map( function ( t ) { return { value: t, label: t }; } );
				const low = q.toLowerCase();
				if ( !hits.some( function ( t ) { return t.toLowerCase() === low; } ) ) {
					items.push( { value: CUSTOM + q, label: 'Use “' + q + '”', description: 'There’s no article for this manufacturer yet' } );
				}
				makerItems.value = items;
			} );
		}
		function onMakerSelect( value ) {
			if ( !value ) { return; }
			makerSelected.value = null;
			makerChosen.value = value.indexOf( CUSTOM ) === 0 ?
				{ name: value.slice( CUSTOM.length ), custom: true } :
				{ name: value };
		}
		function clearMaker() {
			makerChosen.value = null;
			makerItems.value = [];
		}

		// ---- Title ------------------------------------------------------------
		const pageTitle = computed( function () {
			if ( !opt.value ) { return ''; }
			if ( isProduct.value ) {
				return cat.productTitle( name.value, makerChosen.value ? makerChosen.value.name : '' );
			}
			return name.value.trim();
		} );

		// What the wiki said about pageTitle; the verdict is worked out from it
		// and the current park, so choosing another park needs no new request.
		const info = ref( null );
		const checking = ref( false );
		const checkFailed = ref( false );
		let checkTimer = null, checkSeq = 0;
		watch( pageTitle, function ( t ) {
			if ( checkTimer ) { clearTimeout( checkTimer ); }
			const mine = ++checkSeq;
			info.value = null;
			checkFailed.value = false;
			if ( t.length < 2 ) { checking.value = false; return; }
			checking.value = true;
			// "Name (…)" pages matter only for a bare name. A product title
			// always carries its maker in brackets.
			const siblings = !isProduct.value && cat.bareName( t ) === t;
			checkTimer = setTimeout( function () {
				api.titleInfo( t, siblings ).then( function ( res ) {
					if ( mine !== checkSeq ) { return; }
					info.value = res;
					checking.value = false;
				}, function () {
					if ( mine !== checkSeq ) { return; }
					checkFailed.value = true;
					checking.value = false;
				} );
			}, DEBOUNCE_MS );
		}, { immediate: true } );

		// idle | checking | unknown (the check failed) | free | invalid | taken | needsQualifier
		const verdict = computed( function () {
			if ( pageTitle.value.length < 2 ) { return { state: 'idle' }; }
			if ( checking.value ) { return { state: 'checking' }; }
			if ( checkFailed.value ) { return { state: 'unknown' }; }
			if ( !info.value ) { return { state: 'idle' }; }
			return cat.judgeTitle( { title: pageTitle.value, opt: opt.value, park: park.value, info: info.value } );
		} );
		const bare = computed( function () { return cat.bareName( pageTitle.value ); } );
		const needs = computed( function () {
			if ( verdict.value.suggestion || verdict.value.yearExample ) { return 'the park in brackets'; }
			if ( opt.value && opt.value.family === 'park' ) { return 'the country in brackets'; }
			return 'something in brackets that tells it apart';
		} );
		function useSuggestion() {
			name.value = verdict.value.suggestion;
		}

		const missing = computed( function () {
			if ( isAttraction.value && !park.value ) { return 'Choose the park first.'; }
			if ( isProduct.value && !makerChosen.value ) { return 'Choose who makes it first.'; }
			return '';
		} );
		const canCreate = computed( function () {
			return !!pageTitle.value && !missing.value &&
				( verdict.value.state === 'free' || verdict.value.state === 'unknown' );
		} );
		const editHref = computed( function () {
			if ( !canCreate.value ) { return ''; }
			const base = mw.util.getUrl( pageTitle.value );
			return base + ( base.indexOf( '?' ) === -1 ? '?' : '&' ) + cat.queryString( cat.editQuery( opt.value, {
				title: pageTitle.value,
				park: park.value,
				maker: makerChosen.value ? makerChosen.value.name : '',
				sizes: sizes.value
			}, EDITOR ) );
		} );

		// "If it's the same roller coaster, open …"
		const noun = computed( function () {
			const o = opt.value;
			if ( !o ) { return ''; }
			if ( o.family === 'product' ) { return 'product'; }
			if ( o.id === 'other' ) { return 'subject'; }
			return o.label.toLowerCase();
		} );

		function pageHref( title ) { return mw.util.getUrl( title ); }

		return {
			kinds: cat.KINDS, icons: icons, cat: cat, noun: noun,
			kind: kind, opt: opt, isAttraction: isAttraction, isProduct: isProduct,
			stepHeading: stepHeading, nameInput: nameInput, parkLookup: parkLookup,
			pickKind: pickKind, pickOption: pickOption, changeKind: changeKind, changeOption: changeOption,
			park: park, parkSelected: parkSelected, parkItems: parkItems, parkLabel: parkLabel,
			parkRows: parkRowsShown, parkNote: parkNote,
			onParkInput: onParkInput, onParkSelect: onParkSelect, setPlace: setPlace, clearPark: clearPark,
			makerChosen: makerChosen, makerSelected: makerSelected, makerItems: makerItems,
			onMakerInput: onMakerInput, onMakerSelect: onMakerSelect, clearMaker: clearMaker,
			name: name, sizes: sizes, pageTitle: pageTitle,
			verdict: verdict, bare: bare, needs: needs, useSuggestion: useSuggestion,
			missing: missing, canCreate: canCreate, editHref: editHref, pageHref: pageHref
		};
	}
} );
</script>
