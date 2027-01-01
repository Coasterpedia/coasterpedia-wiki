<template>
	<section class="pt-run" :aria-busy="loading ? 'true' : 'false'">
		<header class="pt-run__head">
			<h2 class="pt-run__title">
				<a :href="pageUrl" target="_blank" rel="noopener">{{ run.title }}</a>
			</h2>
			<p class="pt-run__meta">
				<a :href="contribsUrl" target="_blank" rel="noopener">{{ run.user }}</a>
				· {{ run.isNew ? 'new page' : run.revs.length + ( run.revs.length === 1 ? ' edit' : ' edits' ) }}
				· {{ when }}
				· {{ bytesLabel }}
				· <a :href="diffUrl" target="_blank" rel="noopener">{{ run.isNew ? 'Page as created' : 'Full diff' }}</a>
			</p>
			<p v-if="run.movedFrom" class="pt-run__meta">
				Moved here from “{{ run.movedFrom }}” since {{ run.isNew ? 'it was created' : 'this change' }}{{ moved ? ', by ' + moved.user + ' ' + ago( moved.timestamp ) : '' }}.
			</p>
		</header>

		<div class="pt-context">
			<div class="pt-context__cell">
				<span class="pt-label">Editor</span>
				<span v-if="editor">{{ editorLine }}</span>
				<span v-else class="pt-hint">Loading…</span>
				<patrol-greet :user="run.user" :revid="run.toRev" :editor="editor"></patrol-greet>
			</div>
			<div class="pt-context__cell">
				<span class="pt-label">Article</span>
				<span v-if="talk">
					{{ talk.open && talk.open.length ? talk.open.length + ' open ' + ( talk.open.length === 1 ? 'note' : 'notes' ) + ', below' : 'No open notes' }}
					<template v-if="talk.exists">
						· <a :href="talkUrl" target="_blank" rel="noopener">Talk</a>:
						{{ talk.threads ? talk.threads + ( talk.threads === 1 ? ' thread, ' : ' threads, ' ) : '' }}last changed {{ ago( talk.touched ) }}
					</template>
				</span>
				<span v-else class="pt-hint">Loading…</span>
			</div>
		</div>

		<!-- Open notes on the article, each with what a patroller can do to it. -->
		<ul v-if="talk && talk.open && talk.open.length" class="pt-list pt-notes" aria-label="Open notes on this article">
			<li v-for="n in talk.open" :key="n.index" class="pt-note">
				<div class="pt-note__line">
					<div class="pt-note__body">
						<span class="pt-note__head">
							<strong>{{ n.reviewing ? reviewingLabel : 'Needs work' }}</strong>
							<span v-for="r in n.reasons" :key="r" class="t-chip">{{ label( r ) }}</span>
						</span>
						<span v-if="n.note">{{ plain( n.note ) }}</span>
						<span class="pt-hint">
							{{ [ n.by, n.date ].filter( Boolean ).join( ' · ' ) }}{{ n.reviewing ? ' · fixed by ' + n.fixedby + ', waiting for review' : '' }}
						</span>
					</div>
					<div v-if="noteOpen !== n.index" class="pt-note__acts">
						<cdx-button weight="quiet" :disabled="noteBusy" @click="n.reviewing ? noteAsk( n, 'done' ) : noteDone( n )">Mark done</cdx-button>
						<cdx-button v-if="n.reviewing" weight="quiet" :disabled="noteBusy" @click="noteAsk( n, 'notyet' )">Not yet</cdx-button>
						<cdx-button weight="quiet" :disabled="noteBusy" @click="noteAsk( n, 'edit' )">Edit note</cdx-button>
					</div>
				</div>
				<div v-if="noteOpen === n.index" class="pt-note__form">
					<template v-if="noteKind === 'edit'">
						<div class="pt-pills">
							<button
								v-for="r in REASONS"
								:key="r.key"
								type="button"
								class="pt-pill"
								:aria-pressed="noteReasons.indexOf( r.key ) !== -1 ? 'true' : 'false'"
								@click="toggleIn( noteReasons, r.key )"
							>{{ r.label }}</button>
						</div>
						<cdx-text-area v-model="noteText" :rows="2" aria-label="Note" placeholder="What needs doing, in a sentence"></cdx-text-area>
					</template>
					<cdx-field v-else-if="noteKind === 'done'" class="pt-field">
						<template #label>Reply to {{ n.fixedby }}</template>
						<template #help-text>Posted under the note on {{ talk.title }}, signed with your name, and it notifies {{ n.fixedby }}. Leave it empty to mark done without a reply.</template>
						<cdx-text-area v-model="noteText" :rows="2"></cdx-text-area>
					</cdx-field>
					<cdx-text-area v-else v-model="noteText" :rows="2" aria-label="What's still needed" placeholder="What's still needed? (optional)"></cdx-text-area>
					<div class="pt-note__acts">
						<cdx-button action="progressive" :disabled="noteBusy || ( noteKind === 'edit' && !noteReasons.length )" @click="noteSave( n )">
							{{ noteBusy ? 'Saving…' : noteKind === 'edit' ? 'Save note' : noteKind === 'done' ? ( noteText.trim() ? 'Mark done and reply' : 'Mark done' ) : 'Send back' }}
						</cdx-button>
						<cdx-button weight="quiet" :disabled="noteBusy" @click="noteOpen = -1">Cancel</cdx-button>
					</div>
				</div>
			</li>
		</ul>
		<cdx-message v-if="noteError" type="error">{{ noteError }}</cdx-message>

		<cdx-message v-if="loadError" type="error">{{ loadError }}</cdx-message>

		<!-- The change itself. Collapses to its summary line once an outcome is open:
		     the follow-up goes below the answer it depends on (depth becomes sequence). -->
		<div v-if="mode" class="pt-collapsed">
			<span>{{ collapsedLine }}</span>
			<cdx-button weight="quiet" @click="mode = ''">Show the change</cdx-button>
		</div>
		<template v-else>
			<div v-if="checks && ( checks.count || checksError ) && !checksDone" class="pt-warn pt-checks">
				<strong>Worth fixing</strong>
				<ul v-if="checks.count" class="pt-list">
					<li v-for="d in checks.dates" :key="d.found" class="pt-checks__row">
						<span class="pt-checks__what">Date format</span>
						<span>“{{ d.found }}” should be “{{ d.fixed }}”{{ d.count > 1 ? ' (' + d.count + ' times)' : '' }}</span>
						<span class="pt-hint">{{ originText( d.origin ) }}</span>
					</li>
					<li v-for="d in checks.lengths" :key="'len' + d.found" class="pt-checks__row">
						<span class="pt-checks__what">Units</span>
						<span>“{{ d.found }}” should be “{{ d.fixed }}”{{ d.count > 1 ? ' (' + d.count + ' times)' : '' }}{{ d.mismatch ? ( checks.imperial ? '. This article uses imperial units. If the source gives imperial figures, use those instead.' : '. This article uses metric units. If the source gives metric figures, use those instead.' ) : '' }}</span>
						<span class="pt-hint">{{ originText( d.origin ) }}</span>
					</li>
					<li v-if="checks.bold && checks.bold.length" class="pt-checks__row">
						<span class="pt-checks__what">Bold</span>
						<span>{{ boldLine }}</span>
						<span class="pt-hint">{{ originText( boldOrigin ) }}</span>
					</li>
					<li v-if="checks.refs" class="pt-checks__row">
						<span class="pt-checks__what">References</span>
						<span>{{ refsLine }}</span>
						<span class="pt-hint">{{ originText( checks.refs.origin ) }}</span>
					</li>
					<li v-if="checks.slot" class="pt-checks__row">
						<span class="pt-checks__what">Opening date</span>
						<span>{{ slotLine }}</span>
						<span class="pt-hint">{{ originText( checks.slot.origin ) }}</span>
					</li>
					<li v-for="it in checks.items || []" :key="it.key" class="pt-checks__row">
						<span class="pt-checks__what">{{ it.what }}</span>
						<span>{{ it.line }}</span>
						<span class="pt-hint">{{ originText( it.origin ) }}</span>
					</li>
				</ul>
				<div v-if="checks.fixable" class="pt-checks__act">
					<cdx-button :disabled="busy || checksBusy" @click="fixChecks">{{ checksBusy ? 'Fixing…' : ( checks.fixable === 1 ? 'Fix it' : 'Fix all ' + checks.fixable ) }}</cdx-button>
					<span class="pt-checks__note">One edit to the page as it is now{{ checks.us ? ', in American date format' : '' }}.{{ checks.count > checks.fixable ? ' ' + ( checks.count - checks.fixable === 1 ? 'One needs' : ( checks.count - checks.fixable ) + ' need' ) + ' a person, so it leaves ' + ( checks.count - checks.fixable === 1 ? 'that' : 'those' ) + ' alone.' : '' }} You still patrol the change yourself.</span>
				</div>
				<cdx-message v-if="checksError" type="error">{{ checksError }}</cdx-message>
			</div>
			<p v-else-if="checksDone" class="pt-done pt-pad" role="status">Fixed the {{ andList( checksDone ) }}. Patrol the change when you're happy with the rest.</p>
			<!-- The sources the change added, openable without copying them out. -->
			<div v-if="added.length" class="pt-links">
				<span class="pt-label">Links added</span>
				<ul class="pt-list">
					<li v-for="l in added" :key="l.url" class="pt-links__row">
						<a :href="l.url" target="_blank" rel="noopener noreferrer nofollow">
							<strong>{{ l.host }}</strong>{{ pathOf( l ) }}
						</a>
						<span v-if="l.archive" class="pt-hint">archived copy</span>
					</li>
				</ul>
			</div>

			<patrol-coords v-if="coords.length" :rows="coords"></patrol-coords>

			<div v-if="diff" class="t-segmented pt-view" role="group" aria-label="Show the change as">
				<button
					v-for="v in views"
					:key="v.key"
					type="button"
					class="t-segmented__option"
					:aria-pressed="view === v.key ? 'true' : 'false'"
					@click="setView( v.key )"
				>{{ v.label }}</button>
			</div>

			<div v-if="!diff" class="pt-hint pt-pad">Loading the change…</div>
			<template v-else-if="diff.kind === 'diff'">
				<div v-if="view === 'page'" class="pt-preview__body" @click="onPreviewClick">
					<p v-if="!pageHtml" class="pt-hint">{{ pageError || 'Rendering the page…' }}</p>
					<div v-else v-html="pageHtml"></div>
				</div>
				<div v-else class="pt-diff">
					<table class="diff">
						<colgroup>
							<col class="diff-marker">
							<col class="diff-content">
							<col class="diff-marker">
							<col class="diff-content">
						</colgroup>
						<tbody v-html="diff.html"></tbody>
					</table>
					<p v-if="!diff.html" class="pt-hint pt-pad">No text changed (a move, a null edit or a content-model change).</p>
				</div>
			</template>
			<div v-else class="pt-preview">
				<dl class="pt-facts">
					<dt>Sources</dt><dd>{{ newFacts.refs ? newFacts.refs + ( newFacts.refs === 1 ? ' reference' : ' references' ) : 'None' }}</dd>
					<dt>Infobox</dt><dd>{{ newFacts.box ? newFacts.filled + ' of ' + newFacts.fields + ' fields filled' : 'None' }}</dd>
					<dt>Creator</dt><dd>{{ editor ? ( editor.editcount || 0 ) + ' edits in all' : '…' }}</dd>
				</dl>
				<div v-if="dupes.length" class="pt-warn">
					<strong>Possibly a duplicate of <a :href="url( dupes[ 0 ].page )" target="_blank" rel="noopener">{{ dupes[ 0 ].page }}</a></strong>
					<span>Same park and a similar name.</span>
				</div>
				<pre v-if="view === 'source'" class="pt-source">{{ text }}</pre>
				<div v-else class="pt-preview__body" @click="onPreviewClick" v-html="diff.html"></div>
			</div>
		</template>

		<!-- ── Needs work ─────────────────────────────────────────────── -->
		<div v-if="mode === 'needs-work'" class="pt-panel">
			<fieldset class="pt-fieldset">
				<legend class="pt-legend">What needs work?</legend>
				<div class="pt-pills">
					<button
						v-for="r in REASONS"
						:key="r.key"
						type="button"
						class="pt-pill"
						:aria-pressed="reasons.indexOf( r.key ) !== -1 ? 'true' : 'false'"
						@click="toggleReason( r.key )"
					>{{ r.label }}</button>
				</div>
			</fieldset>
			<cdx-field class="pt-field">
				<template #label>Note</template>
				<template #help-text>Goes on {{ talkTitleText }}. Logged-in editors see it at the top of the article, and in Articles needing work, until a patroller or admin marks it done.</template>
				<cdx-text-area v-model="note" :rows="2" placeholder="What needs doing, in a sentence"></cdx-text-area>
			</cdx-field>
			<patrol-composer
				v-model:send="msgSend"
				v-model:text="msgText"
				:user="run.user"
				:page="run.title"
				kind="needs-work"
				:reasons="reasons"
				:note="note"
				:history="history"
			></patrol-composer>
		</div>

		<!-- ── Revert ─────────────────────────────────────────────────── -->
		<div v-if="mode === 'revert'" class="pt-panel">
			<fieldset class="pt-fieldset">
				<legend class="pt-legend">Why revert?</legend>
				<div class="pt-picklist" role="radiogroup">
					<label v-for="r in REVERT" :key="r.key" class="pt-picklist__row" :class="{ 'pt-picklist__row--on': revertReason === r.key }">
						<input v-model="revertReason" type="radio" name="pt-revert" :value="r.key">
						{{ r.label }}{{ r.silent ? ' (no message sent)' : '' }}
					</label>
				</div>
			</fieldset>
			<cdx-field v-if="revertReason === 'other'" class="pt-field">
				<template #label>Reason</template>
				<template #help-text>Goes in the edit summary and the message, after “I've undone your edit to {{ run.title }}:”.</template>
				<cdx-text-input v-model="revertWhy" placeholder="it repeats what the History section already says"></cdx-text-input>
			</cdx-field>

			<!-- When fixing it would take longer than rewriting it: MediaWiki's own
			     undo, opened in the editor, so the revert and the rewrite are one save. -->
			<p v-if="revertInEditor" class="pt-inline">
				<span>Reverted in the editor: this patrols the {{ run.revs.length === 1 ? 'edit' : 'edits' }}{{ revertSilent ? '' : ' and sends the message' }}, and doesn't undo anything itself.</span>
				<cdx-button weight="quiet" @click="revertInEditor = false">Revert here instead</cdx-button>
			</p>
			<p v-else class="pt-inline">
				<cdx-button weight="quiet" @click="openEditor( 'undo' )">Revert in the editor instead ↗</cdx-button>
				<span class="pt-hint">Opens the undo in a new tab, so you can rewrite it before saving.</span>
			</p>

			<cdx-checkbox v-model="revertNote">Also leave a Needs work note on the article</cdx-checkbox>
			<template v-if="revertNote">
				<div class="pt-pills">
					<button
						v-for="r in REASONS"
						:key="r.key"
						type="button"
						class="pt-pill"
						:aria-pressed="reasons.indexOf( r.key ) !== -1 ? 'true' : 'false'"
						@click="toggleReason( r.key )"
					>{{ r.label }}</button>
				</div>
				<cdx-field class="pt-field">
					<template #label>Note</template>
					<template #help-text>What the article still needs, for whoever works on it next. Goes on {{ talkTitleText }}.</template>
					<cdx-text-area v-model="note" :rows="2" placeholder="What needs doing, in a sentence"></cdx-text-area>
				</cdx-field>
			</template>

			<patrol-composer
				v-model:send="msgSend"
				v-model:text="msgText"
				:user="run.user"
				:page="run.title"
				kind="revert"
				:reasons="[ revertReason ]"
				:why="revertReason === 'other' ? revertWhy : ''"
				:note="revertNote ? note : ''"
				:history="history"
				:silent="revertSilent"
			></patrol-composer>
		</div>

		<!-- ── New page: draft or delete ───────────────────────────────── -->
		<div v-if="mode === 'fate'" class="pt-panel">
			<fieldset class="pt-fieldset">
				<legend class="pt-legend">What happens to it?</legend>
				<div class="pt-picklist" role="radiogroup">
					<label class="pt-picklist__row" :class="{ 'pt-picklist__row--on': fate === 'draft' }">
						<input v-model="fate" type="radio" name="pt-fate" value="draft">
						Move to Draft
					</label>
					<span class="pt-picklist__group">{{ canDelete ? 'Delete' : 'Propose deletion' }}</span>
					<label v-for="r in DELETE" :key="r.key" class="pt-picklist__row" :class="{ 'pt-picklist__row--on': fate === r.key }">
						<input v-model="fate" type="radio" name="pt-fate" :value="r.key">
						{{ r.label }}{{ r.silent ? ' (no message sent)' : '' }}
					</label>
				</div>
			</fieldset>

			<cdx-field v-if="fate === 'other'" class="pt-field">
				<template #label>Reason</template>
				<template #help-text>Goes in the {{ canDelete ? 'deletion log' : 'deletion request' }} and the message, after “I've removed {{ run.title }}:”.</template>
				<cdx-text-input v-model="fateWhy" placeholder="it's a copy of the park's press release"></cdx-text-input>
			</cdx-field>

			<template v-if="fate === 'draft'">
				<cdx-checkbox v-model="draftNote">Add a Needs work note to the draft</cdx-checkbox>
				<template v-if="draftNote">
					<div class="pt-pills">
						<button
							v-for="r in REASONS"
							:key="r.key"
							type="button"
							class="pt-pill"
							:aria-pressed="reasons.indexOf( r.key ) !== -1 ? 'true' : 'false'"
							@click="toggleReason( r.key )"
						>{{ r.label }}</button>
					</div>
					<cdx-text-area v-model="note" :rows="2" placeholder="What it needs before it goes live"></cdx-text-area>
				</template>
			</template>

			<template v-if="fate === 'duplicate'">
				<cdx-field class="pt-field">
					<template #label>Duplicate of</template>
					<cdx-lookup
						v-model:selected="targetPicked"
						v-model:input-value="target"
						:menu-items="targetItems"
						placeholder="The existing article"
						@input="onTargetInput"
						@update:selected="onTargetPick"
						@blur="onTargetBlur"
					>
						<template #no-results>No article starts with that.</template>
					</cdx-lookup>
					<template #help-text>
						<span v-if="dupes.length > 1">Also possible:
							<button v-for="d in dupes.slice( 1, 4 )" :key="d.page" type="button" class="pt-linkbtn" @click="pickTarget( d.page )">{{ d.page }}</button>
						</span>
					</template>
				</cdx-field>
				<cdx-checkbox v-model="redirect">Redirect “{{ run.title }}” there instead of deleting it</cdx-checkbox>
				<div v-if="compareRows.length" class="pt-compare">
					<p class="pt-legend">Anything only the new page has?</p>
					<ul class="pt-list">
						<li v-for="row in compareRows" :key="row.key" class="pt-compare__row">
							<span class="pt-compare__key">{{ fieldWords( row.key ) }}</span>
							<span>
								{{ row.value }}
								<span class="pt-hint">· {{ compareWords( row ) }}</span>
							</span>
							<cdx-button v-if="row.status === 'only' && copied.indexOf( row.key ) === -1" :disabled="busy" @click="copy( row )">Copy across</cdx-button>
							<span v-else-if="copied.indexOf( row.key ) !== -1" class="pt-done">Copied</span>
						</li>
					</ul>
				</div>
				<p v-else-if="target && compareState" class="pt-hint">{{ compareState }}</p>
			</template>

			<patrol-composer
				v-model:send="msgSend"
				v-model:text="msgText"
				:user="run.user"
				:page="run.title"
				:kind="fateKind"
				:reasons="[ fate ]"
				:why="fate === 'other' ? fateWhy : ''"
				:note="fateNote"
				:target="fate === 'duplicate' ? target : ''"
				:revision="fateKind === 'redirect' ? run.toRev : 0"
				:history="history"
				:silent="fateSilent"
			></patrol-composer>
		</div>

		<!-- ── Quick fix: a field or two, fixed on the way past ───────────── -->
		<patrol-quickfix
			v-if="mode === 'fix'"
			:run="run"
			:history="history"
			@done="onFixDone"
			@cancel="mode = ''"
		></patrol-quickfix>

		<cdx-message v-if="error" type="error">{{ error }}</cdx-message>

		<!-- Another patroller got here first, or the page moved on. Settled runs
		     block the actions until the reader moves on or carries on anyway. -->
		<div v-if="conflict" class="pt-warn pt-conflict" role="alert">
			<strong>{{ conflictText }}</strong>
			<p class="pt-inline">
				<cdx-button v-if="settled || pending" action="progressive" @click="$emit( 'skip' )">Next in the queue <kbd>J</kbd></cdx-button>
				<cdx-button v-if="conflict.kind === 'again'" @click="$emit( 'reload' )">Reload the queue</cdx-button>
				<cdx-button v-if="( settled || pending ) && conflict.kind !== 'deleted' && conflict.kind !== 'expired'" weight="quiet" @click="carryOn">
					{{ pending ? 'Carry on anyway' : 'Stay on this one' }}
				</cdx-button>
			</p>
		</div>

		<!-- After a trip to the editor, the run still needs patrolling. -->
		<p v-if="editorOpened && !mode" class="pt-inline pt-editor-back" role="status">
			<span>{{ editorOpened === 'undo' ? 'The undo is open in the editor.' : 'The page is open in the editor.' }} Once you've saved it:</span>
			<cdx-button v-if="editorOpened === 'undo'" :disabled="busy" @click="open( 'revert' )">Patrol and tell {{ run.user }}…</cdx-button>
			<span v-else class="pt-hint">patrol it with <kbd>P</kbd>, or leave a note with <kbd>N</kbd>.</span>
		</p>

		<div v-if="mode !== 'fix'" class="pt-actions">
			<template v-if="!mode">
				<cdx-button action="progressive" weight="primary" :disabled="busy || blocked" @click="doPatrol">
					Patrol {{ run.revs.length === 1 ? 'edit' : run.revs.length + ' edits' }} <kbd>P</kbd>
				</cdx-button>
				<cdx-button :disabled="busy || blocked" @click="open( 'fix' )">Quick fix… <kbd>E</kbd></cdx-button>
				<cdx-button :disabled="busy || blocked" @click="open( 'needs-work' )">Needs work… <kbd>N</kbd></cdx-button>
				<cdx-button v-if="!run.isNew" :disabled="busy || blocked" @click="open( 'revert' )">Revert… <kbd>R</kbd></cdx-button>
				<cdx-button v-else :disabled="busy || blocked" @click="open( 'fate' )">Draft or delete… <kbd>D</kbd></cdx-button>
				<cdx-button weight="quiet" :disabled="busy" @click="openEditor( 'edit' )">Edit ↗</cdx-button>
				<cdx-button v-if="!run.isNew" weight="quiet" :disabled="busy" @click="openEditor( 'undo' )">Revert and edit ↗</cdx-button>
				<span class="pt-actions__spacer"></span>
				<cdx-button weight="quiet" :disabled="busy" @click="$emit( 'skip' )">Skip <kbd>J</kbd></cdx-button>
			</template>
			<template v-else>
				<cdx-button action="progressive" weight="primary" :disabled="busy || blocked || !canSubmit" @click="submit">{{ submitLabel }}</cdx-button>
				<cdx-button :disabled="busy" @click="mode = ''">Cancel <kbd>Esc</kbd></cdx-button>
				<span class="pt-actions__spacer"></span>
				<span class="pt-hint">{{ submitHint }}</span>
			</template>
		</div>
	</section>
</template>

<script>
// One run of edits: the change, who made it, what the article already has
// open, and the outcomes. The outcome panels open BELOW the change, which
// collapses to a line, rather than in a box over it.
const { defineComponent } = require( 'vue' );
const { CdxButton, CdxMessage, CdxField, CdxTextArea, CdxTextInput, CdxCheckbox, CdxLookup } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );
const checksLib = require( './patrol-checks.js' );
const PatrolComposer = require( './patrol-composer.vue' );
const PatrolQuickfix = require( './patrol-quickfix.vue' );
const PatrolCoords = require( './patrol-coords.vue' );
const PatrolGreet = require( './patrol-greet.vue' );

const V = core.VOCAB;

module.exports = exports = defineComponent( {
	name: 'PatrolRun',
	components: { CdxButton, CdxMessage, CdxField, CdxTextArea, CdxTextInput, CdxCheckbox, CdxLookup, PatrolComposer, PatrolQuickfix, PatrolCoords, PatrolGreet },
	props: {
		run: { type: Object, required: true },
		rights: { type: Array, default: function () { return []; } }
	},
	emits: [ 'done', 'skip', 'seen', 'reload' ],
	data: function () {
		return {
			REASONS: V.reasons,
			// "Other" goes last, after the revert-only reasons, and asks for the patroller's own words.
			REVERT: V.reasons.filter( function ( r ) { return r.key !== 'other'; } ).concat( V.revertOnly, V.reasons.filter( function ( r ) { return r.key === 'other'; } ) ),
			DELETE: V.deleteArticle.concat( V.reasons.filter( function ( r ) { return r.key === 'other'; } ) ),
			editor: null, talk: null, diff: null, loading: true, loadError: '',
			text: '', dupes: [],
			mode: '', reasons: [], note: '', revertReason: 'source', revertWhy: '',
			fate: 'draft', fateWhy: '', draftNote: true, target: '', redirect: true,
			coords: [],
			checks: null, checksBusy: false, checksDone: null, checksError: '',
			targetPicked: null, targetItems: [], compared: '', lookupSeq: 0, compareSeq: 0,
			compareRows: [], compareState: '', copied: [],
			msgSend: true, msgText: '',
			busy: false, error: '',
			view: this.run.isNew ? 'page' : 'changes', pageHtml: '', pageError: '', added: [],
			noteOpen: -1, noteKind: '', noteReasons: [], noteText: '', noteBusy: false, noteError: '',
			revertNote: false, revertInEditor: false, editorOpened: '',
			moved: null,
			acked: '', pending: null
		};
	},
	computed: {
		pageUrl: function () { return mw.util.getUrl( this.run.title ); },
		contribsUrl: function () { return mw.util.getUrl( 'Special:Contributions/' + this.run.user ); },
		diffUrl: function () {
			return this.run.isNew ?
				mw.util.getUrl( 'Special:PermanentLink/' + this.run.toRev ) :
				mw.util.getUrl( 'Special:Diff/' + this.run.fromRev + '/' + this.run.toRev );
		},
		talkUrl: function () { return this.talk && this.talk.title ? mw.util.getUrl( this.talk.title ) : '#'; },
		talkTitleText: function () { return api.talkTitle( this.run.title ); },
		// What someone else has done to this run, until the reader carries on past it.
		conflict: function () {
			const c = this.run.seen;
			return c && core.conflictKey( c ) !== this.acked ? c : null;
		},
		settled: function () { return core.isSettled( this.conflict ); },
		blocked: function () { return this.settled || ( !!this.pending && !!this.conflict ); },
		conflictText: function () { return this.conflict ? core.conflictLine( this.conflict, this.run, Date.now() ) : ''; },
		reviewingLabel: function () { return V.reviewing || 'Being reviewed'; },
		// Edits read best as a diff; a new page has no diff, so it's page or source.
		views: function () {
			return this.run.isNew ?
				[ { key: 'page', label: 'Page' }, { key: 'source', label: 'Wikitext' } ] :
				[ { key: 'changes', label: 'Changes' }, { key: 'page', label: 'Page' } ];
		},
		history: function () { return this.editor ? this.editor.history : []; },
		canDelete: function () { return this.rights.indexOf( 'delete' ) !== -1; },
		when: function () {
			const d = new Date( this.run.lastTime );
			return d.toLocaleDateString( 'en-GB', { day: 'numeric', month: 'long', year: 'numeric' } ) +
				', ' + d.toLocaleTimeString( 'en-GB', { hour: '2-digit', minute: '2-digit' } );
		},
		bytesLabel: function () {
			const b = this.run.isNew ? this.run.size : this.run.bytes;
			const n = Math.abs( b ).toLocaleString( 'en-GB' );
			return this.run.isNew ? n + ' bytes' : ( b >= 0 ? '+' : '−' ) + n + ' bytes';
		},
		editorLine: function () {
			const e = this.editor;
			if ( e.anon ) {
				return 'Not logged in';
			}
			const since = e.registration ? ' since ' + new Date( e.registration ).toLocaleDateString( 'en-GB', { month: 'long', year: 'numeric' } ) : '';
			const msgs = e.history.length ? ' · ' + e.history.length + ( e.history.length === 1 ? ' earlier message' : ' earlier messages' ) : '';
			return ( e.editcount || 0 ).toLocaleString( 'en-GB' ) + ' edits' + since + msgs;
		},
		refsLine: function () {
			const r = this.checks.refs;
			const n = r.refs === 1 ? '1 citation' : r.refs + ' citations';
			return {
				both: n + ', but no References heading or <references /> tag',
				tag: n + ' and a References heading, but no <references /> tag under it',
				heading: n + ' and a <references /> tag, but no References heading above it'
			}[ r.missing ];
		},
		// One row for all of them: it's one rule, and one fix.
		boldLine: function () {
			const words = this.checks.bold.map( function ( b ) {
				return '“' + b.fixed.replace( /^''|''$/g, '' ) + '”' + ( b.count > 1 ? ' (' + b.count + ' times)' : '' );
			} );
			return 'Only the subject in the first sentence is bold. Unbold ' + words.join( ', ' ) + '.';
		},
		// The newest origin among them: an edit that added one is what matters.
		boldOrigin: function () {
			const o = this.checks.bold.map( function ( b ) { return b.origin; } );
			return o.indexOf( 'edit' ) !== -1 ? 'edit' : o.indexOf( 'since' ) !== -1 ? 'since' : 'page';
		},
		slotLine: function () {
			const s = this.checks.slot;
			const is = 'Status is ' + s.status + ', ';
			if ( !s.fixable ) {
				return is + 'but “' + s.from + '” says ' + s.value + '. One of the two is wrong, and only the page can say which. Edit it.';
			}
			if ( s.drop ) {
				return is + 'so “' + s.to + '” is the date to keep. Clear “' + s.from + '” (' + s.value + ').';
			}
			return is + 'but the date is in “' + s.from + '”. Move ' + s.value + ' to “' + s.to + '”.';
		},
		newFacts: function () {
			const box = core.readInfobox( this.text );
			const keys = box ? box.order.filter( function ( k ) { return !/^\d+$/.test( k ); } ) : [];
			return {
				refs: ( this.text.match( /<ref[\s>]/gi ) || [] ).length,
				box: !!box,
				fields: keys.length,
				filled: keys.filter( function ( k ) { return box.params[ k ]; } ).length
			};
		},
		collapsedLine: function () {
			return this.run.isNew ? 'New page, ' + this.bytesLabel : this.run.revs.length + ( this.run.revs.length === 1 ? ' edit, ' : ' edits, ' ) + this.bytesLabel;
		},
		revertSilent: function () {
			return !!( V.revertOnly.filter( function ( r ) { return r.silent; } ).map( function ( r ) { return r.key; } ).indexOf( this.revertReason ) !== -1 );
		},
		fateSilent: function () {
			const self = this;
			return V.deleteArticle.some( function ( r ) { return r.key === self.fate && r.silent; } );
		},
		// A duplicate with a redirect is only an edit: the text stays in the history.
		fateKind: function () {
			if ( this.fate === 'draft' ) {
				return 'draft';
			}
			return this.fate === 'duplicate' && this.redirect ? 'redirect' : 'delete';
		},
		fateNote: function () {
			if ( this.fate === 'duplicate' && this.copied.length ) {
				return 'I\'ve copied your ' + this.copied.map( core.fieldWords ).join( ', ' ) + ' into it.';
			}
			if ( this.fate === 'draft' && this.draftNote ) {
				return this.note;
			}
			return '';
		},
		canSubmit: function () {
			if ( this.mode === 'needs-work' ) {
				return this.reasons.length > 0;
			}
			if ( this.mode === 'revert' ) {
				return ( this.revertReason !== 'other' || !!this.revertWhy.trim() ) &&
					( !this.revertNote || this.reasons.length > 0 );
			}
			if ( this.mode === 'fate' ) {
				if ( this.fate === 'duplicate' ) {
					// Only an article the compare has found; not whatever is typed.
					return !!this.compared && this.compared === this.target.trim();
				}
				if ( this.fate === 'draft' && this.draftNote ) {
					return this.reasons.length > 0;
				}
				if ( this.fate === 'other' ) {
					return !!this.fateWhy.trim();
				}
			}
			return true;
		},
		submitLabel: function () {
			if ( this.busy ) {
				return 'Working…';
			}
			if ( this.mode === 'needs-work' ) {
				return 'Patrol and add note';
			}
			if ( this.mode === 'revert' ) {
				const send = this.msgSend && !this.revertSilent ? ' and send' : '';
				return this.revertInEditor ? 'Patrol' + send : 'Revert' + send;
			}
			if ( this.fate === 'draft' ) {
				return 'Move to Draft';
			}
			if ( this.fateKind === 'redirect' ) {
				return 'Redirect' + ( this.msgSend ? ' and send' : '' );
			}
			return ( this.canDelete ? 'Delete' : 'Propose deletion' ) + ( this.msgSend && !this.fateSilent ? ' and send' : '' );
		},
		submitHint: function () {
			if ( this.mode === 'needs-work' ) {
				return 'The edit stays in the article and leaves the queue.';
			}
			if ( this.mode === 'revert' ) {
				const note = this.revertNote ? ' Leaves the note on ' + this.talkTitleText + '.' : '';
				return ( this.revertInEditor ? 'Patrols the edits you undid in the editor.' :
					'Undoes all ' + this.run.revs.length + ' and patrols them.' ) + note;
			}
			if ( this.mode === 'fate' && this.fateKind === 'redirect' ) {
				return 'Replaces the page with a redirect. What was written stays in its history.';
			}
			return this.canDelete ? '' : 'Tags the page with {{Delete}} for an admin.';
		}
	},
	watch: {
		// The revert's own reason is the likeliest thing the note is about.
		revertNote: function ( on ) {
			const self = this;
			if ( on && !this.reasons.length && V.reasons.some( function ( r ) { return r.key === self.revertReason; } ) ) {
				this.reasons = [ this.revertReason ];
			}
		},
		fate: function ( v ) {
			if ( v === 'duplicate' && !this.target && this.dupes.length ) {
				this.pickTarget( this.dupes[ 0 ].page );
			}
		}
	},
	mounted: function () {
		const self = this;
		const run = this.run;
		this.onKey = this.key.bind( this );
		window.addEventListener( 'keydown', this.onKey );
		api.editorInfo( run.user ).then( function ( e ) { self.editor = e; } );
		api.talkInfo( run.title ).then( function ( t ) { self.talk = t; } );
		if ( run.movedFrom ) {
			api.lastMove( run.movedFrom ).then( function ( m ) { self.moved = m; } );
		}
		this.loadChecks();
		Promise.all( [
			api.diffHtml( run ).then( function ( d ) { self.diff = d; } ),
			run.isNew ? api.revisionText( run.toRev ).then( function ( t ) {
				self.text = t;
				self.added = checksLib.addedLinks( '', t );
				return api.duplicates( run.title, core.readInfobox( t ) ).then( function ( d ) { self.dupes = d; } );
			} ) : null
		] ).catch( function ( e ) {
			self.loadError = 'Couldn\'t load the change: ' + ( e && e.message || e );
		} ).then( function () {
			self.loading = false;
		} );
	},
	beforeUnmount: function () {
		window.removeEventListener( 'keydown', this.onKey );
		clearTimeout( this.lookupTimer );
	},
	methods: {
		label: core.reasonLabel,
		originText: function ( o ) {
			return { page: 'Already on the page', edit: 'Added in this edit', since: 'Added by a later edit' }[ o ];
		},
		fieldWords: core.fieldWords,
		andList: checksLib.andList,
		url: function ( t ) { return mw.util.getUrl( t ); },
		ago: function ( ts ) {
			const a = core.ageLabel( ts, Date.now() );
			return a === 'Today' ? 'today' : a + ' ago';
		},
		key: function ( e ) {
			const tag = ( e.target && e.target.tagName ) || '';
			if ( /^(INPUT|TEXTAREA|SELECT)$/.test( tag ) || ( e.target && e.target.isContentEditable ) ||
				e.metaKey || e.ctrlKey || e.altKey || this.busy || this.blocked ) {
				return;
			}
			const k = e.key.toLowerCase();
			if ( k === 'escape' && this.mode ) {
				this.mode = '';
			} else if ( !this.mode && k === 'p' ) {
				this.doPatrol();
			} else if ( !this.mode && k === 'e' ) {
				this.open( 'fix' );
			} else if ( !this.mode && k === 'n' ) {
				this.open( 'needs-work' );
			} else if ( !this.mode && k === 'r' && !this.run.isNew ) {
				this.open( 'revert' );
			} else if ( !this.mode && k === 'd' && this.run.isNew ) {
				this.open( 'fate' );
			} else {
				return;
			}
			e.preventDefault();
		},
		open: function ( mode ) {
			this.error = '';
			this.mode = mode;
			this.msgSend = true;
		},
		// The checks are extra: if the texts don't load, there's just no list.
		loadChecks: function () {
			const self = this;
			const run = this.run;
			// Checked against the page as it is now, so a slip someone has fixed
			// since isn't offered; the run's own texts say where each came from.
			Promise.all( [
				run.isNew ? '' : api.revisionText( run.fromRev ),
				api.revisionText( run.toRev ),
				api.pageText( run.title )
			] ).then( function ( t ) {
				self.checks = t[ 2 ].exists ? checksLib.check( t[ 0 ], t[ 1 ], null, t[ 2 ].text, run.title ) : null;
				self.coords = core.coordChanges( t[ 0 ], t[ 1 ] );
				if ( !run.isNew ) {
					self.added = checksLib.addedLinks( t[ 0 ], t[ 1 ] );
				}
			}, function () {} );
		},
		setView: function ( v ) {
			const self = this;
			this.view = v;
			if ( v === 'page' && !this.run.isNew && !this.pageHtml ) {
				this.pageError = '';
				api.previewHtml( this.run.toRev ).then( function ( html ) {
					self.pageHtml = html;
				}, function ( e ) {
					self.pageError = 'Couldn\'t render the page: ' + self.errText( e );
				} );
			}
		},
		pathOf: function ( l ) {
			return l.url.replace( /^https?:\/\/[^/]+/, '' );
		},
		// A note's wikitext as reading text: [[a|b]] reads b.
		plain: function ( v ) {
			return String( v || '' ).replace( /\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/g, '$1' ).replace( /\{\{!\}\}/g, '|' );
		},
		// Links in a rendered page open in a new tab: following one here would
		// leave the queue. Footnote jumps stay in place.
		onPreviewClick: function ( e ) {
			const a = e.target && e.target.closest ? e.target.closest( 'a' ) : null;
			const href = a ? a.getAttribute( 'href' ) || '' : '';
			if ( !href || href.charAt( 0 ) === '#' ) {
				return;
			}
			e.preventDefault();
			window.open( a.href, '_blank', 'noopener' );
		},
		// The regular editor, in a new tab; 'undo' opens MediaWiki's own undo of
		// the whole run there, so the revert and a rewrite are one save.
		openEditor: function ( kind ) {
			const run = this.run;
			const params = kind === 'undo' ? { action: 'edit', undo: run.toRev, undoafter: run.fromRev } : { action: 'edit' };
			window.open( mw.util.getUrl( run.title, params ), '_blank', 'noopener' );
			this.editorOpened = kind;
			if ( kind === 'undo' ) {
				this.revertInEditor = true;
			}
		},
		toggleIn: function ( list, k ) {
			const i = list.indexOf( k );
			if ( i === -1 ) {
				list.push( k );
			} else {
				list.splice( i, 1 );
			}
		},
		noteAsk: function ( n, kind ) {
			this.noteOpen = n.index;
			this.noteKind = kind;
			this.noteReasons = kind === 'edit' ? n.reasons.slice() : [];
			this.noteText = kind === 'edit' ? n.note.replace( /\{\{!\}\}/g, '|' ) : kind === 'done' ? 'Done, thanks.' : '';
			this.noteError = '';
		},
		noteDone: function ( n ) {
			this.noteRun( api.markDone( this.talk.title, n ) );
		},
		noteSave: function ( n ) {
			this.noteRun( this.noteKind === 'edit' ?
				api.updateNote( this.talk.title, n, this.noteReasons, this.noteText ) :
				this.noteKind === 'done' ? api.markDone( this.talk.title, n, this.noteText ) :
				api.notYet( this.talk.title, n, this.noteText ) );
		},
		noteRun: function ( p ) {
			const self = this;
			this.noteBusy = true;
			this.noteError = '';
			p.then( function () {
				self.noteOpen = -1;
				return api.talkInfo( self.run.title ).then( function ( t ) { self.talk = t; } );
			} ).catch( function ( e ) {
				self.noteError = self.errText( e );
			} ).then( function () {
				self.noteBusy = false;
			} );
		},
		fixChecks: function () {
			const self = this;
			this.checksBusy = true;
			this.checksError = '';
			api.fixChecks( this.run.title ).then( function ( done ) {
				self.checksDone = done;
			}, function ( e ) {
				self.checksError = self.errText( e );
				// Someone may have fixed some of it meanwhile: show what's left.
				self.loadChecks();
			} ).then( function () {
				self.checksBusy = false;
			} );
		},
		onFixDone: function ( words ) {
			this.$emit( 'done', this.run.key, words );
		},
		toggleReason: function ( k ) {
			const i = this.reasons.indexOf( k );
			if ( i === -1 ) {
				this.reasons.push( k );
			} else {
				this.reasons.splice( i, 1 );
			}
		},
		pickTarget: function ( page ) {
			this.target = page;
			this.loadCompare();
		},
		// Articles starting with what's typed; the likely duplicates are already
		// offered under the box.
		onTargetInput: function ( v ) {
			const self = this;
			const q = ( v || '' ).trim();
			const own = this.run.title;
			clearTimeout( this.lookupTimer );
			const seq = ++this.lookupSeq;
			if ( q !== this.compared ) {
				this.compared = '';
				this.compareRows = [];
				this.compareState = '';
			}
			if ( !q ) {
				this.targetItems = [];
				return;
			}
			this.lookupTimer = setTimeout( function () {
				api.searchPages( q ).then( function ( titles ) {
					if ( seq !== self.lookupSeq ) {
						return;
					}
					self.targetItems = titles.filter( function ( t ) { return t !== own; } ).map( function ( t ) {
						return { value: t, label: t };
					} );
				}, function () {
					if ( seq === self.lookupSeq ) {
						self.targetItems = [];
					}
				} );
			}, 250 );
		},
		onTargetPick: function ( v ) {
			if ( v ) {
				this.pickTarget( v );
			}
		},
		// A title typed in full and never picked still gets compared.
		onTargetBlur: function () {
			const q = this.target.trim();
			if ( q && q !== this.compared ) {
				this.loadCompare();
			}
		},
		loadCompare: function () {
			const self = this;
			const target = this.target.trim();
			const seq = ++this.compareSeq;
			this.compared = '';
			this.compareRows = [];
			this.compareState = 'Comparing infoboxes…';
			if ( !target ) {
				this.compareState = '';
				return;
			}
			api.pageText( target ).then( function ( p ) {
				if ( seq !== self.compareSeq ) {
					return;
				}
				if ( !p.exists ) {
					self.compareState = 'There is no article called “' + target + '”.';
					return;
				}
				if ( p.title === self.run.title ) {
					self.compareState = 'That\'s this page.';
					return;
				}
				self.target = p.title;
				self.compared = p.title;
				const rows = core.compareInfoboxes( core.readInfobox( self.text ), core.readInfobox( p.text ) );
				self.compareRows = rows.filter( function ( r ) { return r.status !== 'same'; } );
				self.compareState = rows.length ? 'Everything in the new infobox is already there.' : 'The new page has no infobox to compare.';
			}, function ( e ) {
				if ( seq === self.compareSeq ) {
					self.compareState = 'Couldn\'t read “' + target + '”: ' + self.errText( e );
				}
			} );
		},
		compareWords: function ( row ) {
			return {
				only: 'blank in the existing article',
				missing: 'not a field in its infobox',
				differs: 'the existing article says ' + row.existing
			}[ row.status ] || '';
		},
		copy: function ( row ) {
			const self = this;
			this.busy = true;
			this.error = '';
			api.copyField( this.compared, row.key, row.value, this.run.title ).then( function () {
				self.copied.push( row.key );
			}, function ( e ) {
				self.error = self.errText( e );
			} ).then( function () { self.busy = false; } );
		},
		errText: function ( e ) {
			return ( e && e.message ) || String( e || 'Something went wrong.' );
		},
		revids: function () {
			return this.run.revs.map( function ( r ) { return r.revid; } );
		},
		message: function ( kind, labels ) {
			if ( !this.msgSend || !this.msgText.trim() ) {
				return Promise.resolve();
			}
			const heading = kind === 'new' ? 'Your new page ' + this.run.title : 'Your edits to ' + this.run.title;
			return api.sendMessage( this.run.user, { text: this.msgText, labels: labels, page: this.run.title, heading: heading } );
		},
		finish: function ( p, words ) {
			const self = this;
			this.busy = true;
			this.error = '';
			p.then( function () {
				self.$emit( 'done', self.run.key, words );
			}, function ( e ) {
				self.error = self.errText( e );
			} ).then( function () { self.busy = false; } );
		},
		/**
		 * Check the run is still waiting, then start it. A later edit by someone
		 * else only stops actions that write to the page or the editor; a plain
		 * patrol of this run is just as right after it.
		 */
		act: function ( start, words, plain ) {
			const self = this;
			const run = this.run;
			this.busy = true;
			this.error = '';
			api.runState( run ).then( function ( state ) {
				return core.runConflict( run, state, api.me(), Date.now() );
			}, function () {
				// The check is a courtesy: if it can't be read, the write will say.
				return null;
			} ).then( function ( c ) {
				const stops = c && core.conflictKey( c ) !== self.acked && !( plain && !core.isSettled( c ) );
				if ( !stops ) {
					self.finish( start(), words );
					return;
				}
				self.busy = false;
				self.pending = { start: start, words: words };
				self.$emit( 'seen', run.key, c );
			} );
		},
		carryOn: function () {
			const p = this.pending;
			this.acked = core.conflictKey( this.run.seen );
			this.pending = null;
			if ( p ) {
				this.finish( p.start(), p.words );
			}
		},
		doPatrol: function () {
			const n = this.run.revs.length;
			const revids = this.revids();
			this.act( function () { return api.patrolRevs( revids ); }, 'Patrolled ' + ( n === 1 ? 'an edit' : n + ' edits' ) + ' to ' + this.run.title, true );
		},
		submit: function () {
			const self = this;
			const run = this.run;
			if ( this.mode === 'needs-work' ) {
				const labels = this.reasons.map( core.reasonLabel );
				this.act( function () {
					return api.patrolRevs( self.revids() ).then( function () {
						return api.addNote( run.title, { reasons: self.reasons, note: self.note, user: run.user, revs: run.fromRev + '-' + run.toRev } );
					} ).then( function () {
						return self.message( run.isNew ? 'new' : 'edit', labels );
					} );
				}, 'Noted ' + run.title + ' as needing work' );
			} else if ( this.mode === 'revert' ) {
				const label = core.reasonLabel( this.revertReason );
				const why = this.revertReason === 'other' ? this.revertWhy.trim() : label.toLowerCase();
				const summary = 'Reverted ' + ( run.revs.length === 1 ? 'edit' : run.revs.length + ' edits' ) +
					' by [[Special:Contributions/' + run.user + '|' + run.user + ']]: ' + why;
				const noted = this.revertNote;
				const inEditor = this.revertInEditor;
				this.act( function () {
					// Reverted in the editor already: nothing to undo here.
					return ( inEditor ? Promise.resolve() : api.undoRun( run, summary ) ).then( function () {
						return api.patrolRevs( self.revids() );
					} ).then( function () {
						return noted ? api.addNote( run.title, { reasons: self.reasons, note: self.note, user: run.user, revs: run.fromRev + '-' + run.toRev } ) : null;
					} ).then( function () {
						return self.revertSilent ? null : self.message( 'edit', [ label ] );
					} );
				}, ( inEditor ? 'Patrolled ' : 'Reverted ' ) + run.title + ( noted ? ' and left a note' : '' ) );
			} else if ( this.mode === 'fate' ) {
				this.submitFate();
			}
		},
		submitFate: function () {
			const self = this;
			const run = this.run;
			const fate = this.fate;
			const label = core.labelOf( this.DELETE, fate );
			if ( fate === 'draft' ) {
				const labels = this.draftNote ? this.reasons.map( core.reasonLabel ) : [ 'Moved to Draft' ];
				const why = 'Not ready for the main namespace yet' +
					( this.draftNote && this.reasons.length ? ': ' + labels.join( ', ' ).toLowerCase() : '' );
				this.act( function () {
					return api.moveToDraft( run.title, why ).then( function ( to ) {
						return api.patrolRevs( self.revids() ).catch( function () {} ).then( function () {
							return self.draftNote ? api.addNote( to, { reasons: self.reasons, note: self.note, user: run.user, revs: '0-' + run.toRev } ) : null;
						} );
					} ).then( function () {
						return self.message( 'new', labels );
					} );
				}, 'Moved ' + run.title + ' to Draft' );
				return;
			}
			const target = this.compared;
			if ( this.fateKind === 'redirect' ) {
				this.act( function () {
					return api.redirectPage( run.title, target, run.toRev ).then( function () {
						return api.patrolRevs( self.revids() );
					} ).then( function () {
						return self.message( 'new', [ label ] );
					} );
				}, 'Redirected ' + run.title + ' to ' + target );
				return;
			}
			const reason = fate === 'duplicate' ? 'Duplicate of [[' + target + ']]' : fate === 'other' ? this.fateWhy.trim() : label;
			const silent = this.fateSilent;
			const canDelete = this.canDelete;
			this.act( function () {
				const p = canDelete ? api.deletePage( run.title, reason ) : api.proposeDeletion( run.title, reason ).then( function () {
					return api.patrolRevs( self.revids() );
				} );
				return p.then( function () {
					return silent ? null : self.message( 'new', [ label ] );
				} );
			}, ( canDelete ? 'Deleted ' : 'Proposed deleting ' ) + run.title );
		}
	}
} );
</script>
