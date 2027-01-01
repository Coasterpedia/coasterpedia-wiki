<template>
	<cdx-dialog
		class="iw-dialog iw-docedit"
		:open="isOpen"
		title="Edit file details"
		:subtitle="pageTitle"
		close-button-label="Close"
		:use-close-button="true"
		:primary-action="primaryAction"
		:default-action="defaultAction"
		@primary="save"
		@default="close( false )"
		@update:open="onToggle"
	>
		<div v-if="loading" class="iw-progress">
			<span class="iw-progress__text">Reading the file page…</span>
			<cdx-progress-bar aria-label="Reading the file page" inline></cdx-progress-bar>
		</div>

		<cdx-message v-else-if="fatal" type="error">
			{{ fatal }}
			<p>
				<a :href="editUrl">Edit the page by hand</a> instead.
			</p>
		</cdx-message>

		<template v-else>
			<cdx-message v-if="saveError" type="error" class="iw-docedit__error">{{ saveError }}</cdx-message>

			<subject-stage
				:files="stageFiles"
				heading=""
				sub=""
				cta=""
				:gallery="false"
				@apply="onSubject"
				@complete="( v ) => { subjectComplete = v; }"
			></subject-stage>

			<div class="iw-docedit__details">
				<cdx-field v-if="canMove" class="iw-details__field">
					<template #label>File name</template>
					<template #description>Changing this renames the file and leaves a redirect, so pages using the old name keep working. We add “.{{ extension }}” for you.</template>
					<cdx-text-input v-model="titleStem"></cdx-text-input>
					<div v-if="titleSuggestion && titleSuggestion !== titleStem" class="iw-docedit__suggest">
						<span class="iw-docedit__suggest-label">Suggested:</span>
						<button type="button" class="iw-linkbtn" @click="titleStem = titleSuggestion">
							{{ titleSuggestion }}
						</button>
					</div>
				</cdx-field>

				<cdx-field class="iw-details__field">
					<template #label>Description</template>
					<!-- The label is built in setup, not inline: a '}}' inside a
					     mustache closes the interpolation early and takes the whole
					     gadget down with a syntax error. -->
					<template v-if="wrapperLabel" #description>Kept inside its <code>{{ wrapperLabel }}</code> language wrapper.</template>
					<cdx-text-area v-model="description" placeholder="What's happening in the photo."></cdx-text-area>
				</cdx-field>

				<cdx-field class="iw-details__field">
					<template #label>Categories</template>
					<template #description>Every category this page is in. Removing one here removes it from the page.</template>
					<category-picker :categories="categories" @change="onCategories"></category-picker>
					<div v-if="categorySuggestions.length" class="iw-docedit__suggest">
						<span class="iw-docedit__suggest-label">Suggested:</span>
						<button
							v-for="name in categorySuggestions"
							:key="name"
							type="button"
							class="iw-linkbtn"
							@click="addCategory( name )"
						>{{ name }}</button>
					</div>
				</cdx-field>
			</div>
		</template>
	</cdx-dialog>
</template>

<script>
// The file-page editor: correct what a File page says about its own photo,
// without opening the wikitext.
//
// It exists for the backfill. ~23k files predate {{Image documentation}}
// carrying attraction/park/type at all, and the bot can only reach the ones
// whose description parses as "[[Ride]] at [[Park]]" — every other shape was
// deliberately left for a human. Hand-editing one is a minute of wikitext; this
// is meant to be ten seconds, which is the difference between the remainder
// getting done and not.
//
// The subject half is not a lookalike of the wizard's Subject stage — it IS that
// component, mounted with one synthetic photo. A second implementation would
// drift, and the rules it would drift from (which types carry a park, when "no
// park" is an answer rather than a gap) are the subtle part.
//
// The governing principle for everything else: NOTHING changes unless it was
// changed here. The description, file name and categories are seeded from the
// page and written back only as edited, and anything the wizard would have
// computed is offered as a chip to click, never applied silently. These pages
// have years of hand work on them, and an editor that "tidies" on save cannot be
// trusted with them.
const { defineComponent, ref, computed } = require( 'vue' );
const { CdxDialog, CdxField, CdxTextInput, CdxTextArea, CdxMessage, CdxProgressBar } = require( '@wikimedia/codex' );
const SubjectStage   = require( './image-wizard-subject-stage.vue' );
const CategoryPicker = require( './image-wizard-category-picker.vue' );
const wikitext       = require( './image-wizard-wikitext.js' );
const api            = require( './image-wizard-api.js' );

// The params this editor owns. Anything else on the page — source, author,
// licence, coordinates, the logo backfill's `subject=` — is read past and left
// exactly as found.
const OWNED = [ 'attraction', 'park', 'operator', 'type', 'description' ];

// mw.util is not a declared dependency of this gadget, so every file that wants
// a page URL feature-tests it and falls back to wgArticlePath. Same helper, same
// reason — see image-wizard-finish-stage.vue.
function pageUrl( title, query ) {
	if ( window.mw && mw.util && mw.util.getUrl ) { return mw.util.getUrl( title, query ); }
	const path = ( window.mw && mw.config.get( 'wgArticlePath' ) ) || '/wiki/$1';
	const base = path.replace( '$1', encodeURIComponent( String( title ).replace( / /g, '_' ) ) );
	if ( !query ) { return base; }
	return base + '?' + Object.keys( query ).map( function ( k ) {
		return encodeURIComponent( k ) + '=' + encodeURIComponent( query[ k ] );
	} ).join( '&' );
}

function splitExtension( name ) {
	const m = /^(.*)\.([^.]+)$/.exec( name );
	return m ? { stem: m[ 1 ], ext: m[ 2 ] } : { stem: name, ext: '' };
}

module.exports = exports = defineComponent( {
	name: 'ImageDocEditor',
	components: { CdxDialog, CdxField, CdxTextInput, CdxTextArea, CdxMessage, CdxProgressBar, SubjectStage, CategoryPicker },

	setup() {
		const isOpen  = ref( false );
		const loading = ref( false );
		const saving  = ref( false );
		const fatal   = ref( '' );
		const saveError = ref( '' );

		// The fetched page, and the values seeded from it. `original` is kept so
		// Save can tell what actually changed and write nothing else.
		const page    = ref( null );
		const pageTitle = ref( '' );
		const extension = ref( '' );
		const canMove = ref( false );

		const subject   = ref( null );
		const subjectComplete = ref( false );
		// Where the photo was taken and when, for the park suggestions and the
		// suggested title's year. Read, never written — the editor does not
		// manage the coordinate params, and materialising EXIF the page never
		// claimed would be exactly the silent rewrite it exists to avoid.
		const gps  = ref( null );
		const date = ref( '' );
		const titleStem = ref( '' );
		const description = ref( '' );
		// The language template the description was found inside, if any — see
		// wikitext.unwrapLanguage. null for the great majority of pages.
		const wrapper = ref( null );
		const categories  = ref( [] );
		const original    = ref( { titleStem: '', description: '', categories: [] } );

		const titleSuggestion = ref( '' );

		// "{{en}}", for the hint under the description field.
		const wrapperLabel = computed( function () {
			return wrapper.value ? '{{' + wrapper.value.lang + '}}' : '';
		} );

		const editUrl = computed( function () {
			return pageUrl( pageTitle.value, { action: 'edit' } );
		} );

		// The Subject stage takes a list of photo records. One synthetic record,
		// rebuilt whenever the subject changes so the stage's completeness check
		// re-runs against the current answer.
		//
		// `exif` carries the photo's coordinates, which is what makes the park
		// picker offer nearby parks here just as it does on a fresh upload — the
		// stage reads f.exif.gps and hands it down the cascade. On an old photo
		// with no park recorded, the camera's own answer is usually the shortest
		// route to the right one, which is the entire point of this editor.
		const stageFiles = computed( function () {
			return [ { id: 'doc', subject: subject.value || {}, exif: { gps: gps.value } } ];
		} );

		// Categories the wizard would have filed this photo under, that the page
		// is not already in. Offered, never applied — a park change SHOULD usually
		// bring its category along, but "usually" is not good enough to rewrite
		// someone's categories behind their back.
		const categorySuggestions = computed( function () {
			if ( !subject.value ) { return []; }
			return api.autoCategories( subject.value )
				.map( function ( c ) { return String( c ).replace( /^Category:/, '' ); } )
				.filter( function ( name ) { return categories.value.indexOf( name ) === -1; } );
		} );

		const dirty = computed( function () {
			if ( !page.value ) { return false; }
			return titleStem.value !== original.value.titleStem ||
				description.value !== original.value.description ||
				JSON.stringify( categories.value ) !== JSON.stringify( original.value.categories ) ||
				JSON.stringify( api.subjectParams( subject.value ) ) !== JSON.stringify( original.value.params );
		} );

		const primaryAction = computed( function () {
			return {
				label: saving.value ? 'Saving…' : 'Save',
				actionType: 'progressive',
				// The same rule the wizard's Continue uses, via the stage's own
				// `complete` event rather than a second copy of it here.
				disabled: saving.value || loading.value || !!fatal.value || !subjectComplete.value
			};
		} );
		const defaultAction = computed( function () {
			return { label: 'Cancel', disabled: saving.value };
		} );

		function open( payload ) {
			const title = ( payload && payload.title ) || mw.config.get( 'wgPageName' );
			isOpen.value  = true;
			loading.value = true;
			fatal.value   = '';
			saveError.value = '';
			saving.value  = false;
			page.value    = null;
			pageTitle.value = title.replace( /_/g, ' ' );
			titleSuggestion.value = '';

			Promise.all( [ api.fetchFilePage( title ), api.checkUploadAccess() ] )
				.then( function ( results ) {
					const fetched = results[ 0 ];
					const access  = results[ 1 ];
					if ( fetched.missing ) {
						fatal.value = 'This file page doesn’t exist.';
						return;
					}
					const params = wikitext.readParams( fetched.text );
					if ( !params ) {
						fatal.value = 'This page has no {{Image documentation}} template, so there is nothing here to edit.';
						return;
					}
					if ( !access.loggedIn || access.missing.indexOf( 'edit' ) !== -1 ) {
						fatal.value = 'You don’t have permission to edit this page.';
						return;
					}
					page.value = fetched;
					pageTitle.value = fetched.title;
					canMove.value = ( access.rights || [] ).indexOf( 'movefile' ) !== -1;

					const bare = fetched.title.replace( /^[^:]+:/, '' );
					const split = splitExtension( bare );
					extension.value = split.ext;
					titleStem.value = split.stem;

					const cats = wikitext.readCategories( fetched.text ).map( function ( c ) { return c.name; } );
					subject.value     = api.subjectFromParams( params, cats );
					categories.value  = cats;

					// {{en|1=…}} is markup about the description, not part of it.
					// Show the sentence; keep the wrapper aside to put back on save.
					const raw = params.description || '';
					wrapper.value     = wikitext.unwrapLanguage( raw );
					description.value = wrapper.value ? wrapper.value.inner : raw;

					original.value = {
						titleStem: split.stem,
						description: description.value,
						// The raw value exactly as the page had it, so a description
						// left alone is written back byte-identical — re-wrapping an
						// unedited one could still normalise its spacing, and this
						// editor does not touch what it was not asked to.
						descriptionRaw: raw,
						categories: cats.slice(),
						params: api.subjectParams( subject.value )
					};
					seedGeo( fetched.title, params, fetched.text );
					refreshTitleSuggestion();
					return null;
				} )
				.catch( function () {
					fatal.value = 'Couldn’t read the file page.';
				} )
				.then( function () {
					loading.value = false;
				} );
		}

		/**
		 * Where and when the photo was taken.
		 *
		 * Three sources, in descending order of how much someone meant them:
		 *
		 *   1. the doc template's own latitude/longitude params — what the wizard
		 *      writes;
		 *   2. a {{Location}} / {{Coord}} elsewhere on the page — what an imported
		 *      or hand-written file carries instead, and the common case rather
		 *      than a fallback;
		 *   3. the file's EXIF, read back off the wiki.
		 *
		 * Anything a person typed beats what the camera guessed, so EXIF is last —
		 * on a scanned or corrected photo it can be plain wrong.
		 *
		 * The EXIF read is deliberately not awaited: suggestions arriving a moment
		 * after the dialog opens is fine, a dialog that waits on a second
		 * round-trip before rendering is not.
		 *
		 * @param {string} title
		 * @param {Object} params
		 * @param {string} text the page wikitext
		 */
		let geoSeq = 0;
		function seedGeo( title, params, text ) {
			gps.value  = null;
			date.value = params.date || '';
			const lat = parseFloat( params.latitude );
			const lon = parseFloat( params.longitude );
			if ( !isNaN( lat ) && !isNaN( lon ) ) {
				gps.value = { lat: lat, lon: lon };
			} else {
				gps.value = wikitext.readCoordinates( text );
			}
			if ( gps.value && date.value ) { return; }
			const mine = ++geoSeq;
			// Deferred into a promise so that a synchronous throw in here becomes
			// a rejection like any other. Coordinates are a convenience; losing
			// them must never be the reason the dialog fails to open.
			Promise.resolve().then( function () {
				return api.fileGeo( title );
			} ).then( function ( geo ) {
				if ( mine !== geoSeq ) { return; }
				if ( !gps.value && geo.gps ) { gps.value = geo.gps; }
				if ( !date.value && geo.date ) {
					date.value = geo.date;
					// The year is part of the auto title, so a date arriving late
					// has to re-ask for the suggestion.
					refreshTitleSuggestion();
				}
			} ).catch( function () {} );
		}

		// The suggestion follows the subject: correcting the park changes the name
		// the wizard would give this file, and a stale suggestion would offer the
		// old one. Sequenced so a slow response can't overwrite a newer answer.
		let suggestSeq = 0;
		function refreshTitleSuggestion() {
			if ( !canMove.value || !subject.value ) { return; }
			const mine = ++suggestSeq;
			// The date feeds the stem's year — "Nemesis (Alton Towers) 2013" — so
			// it has to be the page's own, not a blank.
			const photo = { subject: subject.value, details: { date: date.value } };
			api.suggestTitle( photo, original.value.titleStem )
				.then( function ( suggestion ) {
					if ( mine === suggestSeq ) { titleSuggestion.value = suggestion || ''; }
				} )
				.catch( function () {
					if ( mine === suggestSeq ) { titleSuggestion.value = ''; }
				} );
		}

		function onSubject( patches ) {
			const patch = ( patches || [] )[ 0 ];
			if ( !patch ) { return; }
			subject.value = patch.subject;
			// The subject owns the category list too (the cascade's "Other" picker
			// writes into it), so keep the field in step with it.
			if ( patch.subject && patch.subject.categories ) {
				categories.value = patch.subject.categories.slice();
			}
			refreshTitleSuggestion();
		}
		function onCategories( names ) {
			categories.value = ( names || [] ).slice();
			subject.value = Object.assign( {}, subject.value, { categories: categories.value.slice() } );
		}
		function addCategory( name ) {
			if ( categories.value.indexOf( name ) !== -1 ) { return; }
			onCategories( categories.value.concat( name ) );
		}

		/**
		 * The description as it should be written back.
		 *
		 * Untouched, it goes back exactly as it was found — the wrapper included,
		 * spacing and all. Edited, the sentence is put back inside the same
		 * wrapper it came out of, so hiding the markup never becomes deleting it.
		 *
		 * @return {string}
		 */
		function descriptionForSave() {
			if ( description.value === original.value.description ) {
				return original.value.descriptionRaw;
			}
			// Only an EDITED description is escaped. A bare '|' or a stray '}}'
			// typed here would end the param — or {{Image documentation}} itself —
			// and take the page's Cargo row with it. The untouched branch above
			// deliberately never reaches this: re-escaping a value nobody changed
			// would rewrite pages this editor was asked to leave alone.
			const edited = api.escapeParamValue( description.value );
			if ( !wrapper.value ) { return edited; }
			// An emptied description drops the wrapper with it — an empty
			// {{en|1=}} is litter, and writeParams removes the param outright.
			if ( !description.value.trim() ) { return ''; }
			return wikitext.wrapLanguage( wrapper.value, edited );
		}

		function save() {
			if ( saving.value || !page.value ) { return; }
			saving.value = true;
			saveError.value = '';

			const params = api.subjectParams( subject.value );
			let text = wikitext.writeParams( page.value.text, {
				attraction: params.attraction,
				park:       params.park,
				operator:   params.operator,
				type:       params.type,
				description: descriptionForSave()
			} );
			if ( text === null ) {
				saving.value = false;
				saveError.value = 'Couldn’t find the template to update. Edit the page by hand.';
				return;
			}
			text = wikitext.writeCategories( text, categories.value );

			const renamed = canMove.value && titleStem.value.trim() &&
				titleStem.value.trim() !== original.value.titleStem;
			const newTitle = 'File:' + titleStem.value.trim() +
				( extension.value ? '.' + extension.value : '' );

			// Content first, rename second. The edit is pinned to the revision this
			// dialog was seeded from, and moving first would invalidate that (and
			// the title it is addressed to). If the move then fails, the content
			// edit still stands and is reported as such — the reverse order could
			// leave the page renamed with the correction lost.
			const contentChanged = text !== page.value.text;
			const step = contentChanged ?
				api.saveFilePage( page.value, text, 'Updated file details' ) :
				Promise.resolve( null );

			step
				.then( function () {
					if ( !renamed ) { return null; }
					return api.moveFile( page.value.title, newTitle, 'Renamed to match its subject' )
						.catch( function ( code ) {
							// The content did save; only the rename didn't. Say exactly
							// that rather than letting a generic failure imply the whole
							// edit was lost.
							return Promise.reject( new Error(
								'We saved the details, but couldn’t rename the file (' + code + ').'
							) );
						} );
				} )
				.then( function () {
					if ( !contentChanged && !renamed ) {
						isOpen.value = false;
						saving.value = false;
						return;
					}
					// Cargo re-reads on the edit; the page in the browser is showing
					// the render from before it. Land on the new name when renamed.
					window.location.href = pageUrl( renamed ? newTitle : page.value.title );
				} )
				.catch( function ( err ) {
					saving.value = false;
					const code = err && err.message ? err.message : String( err );
					saveError.value = code === 'editconflict' ?
						'Someone else edited this page while it was open. Reload and try again.' :
						'Couldn’t save: ' + code;
				} );
		}

		function close( deliberate ) {
			if ( saving.value ) { return; }
			if ( !deliberate && dirty.value &&
				!window.confirm( 'Discard your changes to this file page?' ) ) {
				return;
			}
			isOpen.value = false;
		}
		function onToggle( value ) {
			if ( !value ) { close( false ); }
		}

		return {
			isOpen, loading, saving, fatal, saveError, pageTitle, extension, canMove,
			stageFiles, subjectComplete, titleStem, titleSuggestion, description, wrapper, wrapperLabel,
			categories, categorySuggestions, editUrl, primaryAction, defaultAction,
			open, close, onToggle, onSubject, onCategories, addCategory, save
		};
	}
} );
</script>
