package app.lastfill.lastfill

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.Editable
import android.text.InputType
import android.text.TextUtils
import android.text.TextWatcher
import android.text.method.HideReturnsTransformationMethod
import android.text.method.PasswordTransformationMethod
import android.util.TypedValue
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.View
import android.view.autofill.AutofillManager
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Login and password as real Android fields inside the Flutter screen.
 * LastPass 6.65 ignores Flutter's own text fields but fills these.
 * Flutter only gets lengths and the first character that can't be typed; the text itself
 * leaves this class only in "read", when the user taps Send.
 *
 * Heights are fixed (see login_fields.dart, which computes the same total).
 */
class LoginFieldsView(context: Context, messenger: BinaryMessenger) : PlatformView {
    private val channel = MethodChannel(messenger, "lastfill/login_fields")
    private val dp = context.resources.displayMetrics.density
    private var allowed = ""
    private var emojiError = ""
    private var characterError = ""
    private var colors: Map<String, Int> = emptyMap()

    private inner class Field(context: Context, icon: Int, variation: Int, autofillHint: String, isPassword: Boolean) {
        val label = TextView(context).apply { setTextSize(TypedValue.COMPLEX_UNIT_DIP, 12f) }
        val error = TextView(context).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_DIP, 11f)
            setTypeface(typeface, Typeface.BOLD)
            setSingleLine()
            ellipsize = TextUtils.TruncateAt.END
            gravity = Gravity.BOTTOM
            visibility = View.GONE
        }
        val image = ImageView(context).apply { setImageResource(icon) }
        val input = EditText(context).apply {
            id = View.generateViewId()
            inputType = InputType.TYPE_CLASS_TEXT or variation
            imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING or
                if (isPassword) EditorInfo.IME_ACTION_DONE else EditorInfo.IME_ACTION_NEXT
            setAutofillHints(autofillHint)
            setTextSize(TypedValue.COMPLEX_UNIT_DIP, 15f)
            setSingleLine()
            // setSingleLine can reset the password dots
            if (isPassword) transformationMethod = PasswordTransformationMethod.getInstance()
            background = null
            setPadding(0, 0, 0, 0)
            gravity = Gravity.CENTER_VERTICAL
        }
        val eye = if (!isPassword) null else ImageView(context).apply {
            setImageResource(R.drawable.ic_eye)
            scaleType = ImageView.ScaleType.CENTER
        }
        val row = LinearLayout(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(px(12), 0, px(if (isPassword) 2 else 12), 0)
            addView(image, LinearLayout.LayoutParams(px(17), px(17)).apply { marginEnd = px(10) })
            addView(input, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f))
            eye?.let { addView(it, LinearLayout.LayoutParams(px(42), LinearLayout.LayoutParams.MATCH_PARENT)) }
        }
        val group = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            addView(label, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, px(LABEL)))
            addView(row, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, px(ROW)))
            addView(error, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, px(ERROR)))
        }
        var used = true

        /** The first character the chosen layout can't type, or null. */
        fun badCharacter(): String? {
            val text = input.text
            var i = 0
            while (i < text.length) {
                val code = Character.codePointAt(text, i)
                val end = i + Character.charCount(code)
                if (code !in 0x20..0x7E && !allowed.contains(String(Character.toChars(code)))) {
                    return text.subSequence(i, end).toString()
                }
                i = end
            }
            return null
        }

        fun paint() {
            val bad = badCharacter()
            fun color(name: String) = colors[name] ?: 0
            label.setTextColor(color("textMuted"))
            input.setTextColor(color("text"))
            input.setHintTextColor(color("textDim"))
            error.setTextColor(color("danger"))
            image.imageTintList = ColorStateList.valueOf(color("textDim"))
            eye?.imageTintList = ColorStateList.valueOf(color(if (visible) "accent" else "textDim"))
            row.background = GradientDrawable().apply {
                cornerRadius = 12 * dp
                setColor(color(if (bad != null) "errorFill" else "elevated"))
                setStroke(
                    px(1).coerceAtLeast(1) * (if (bad != null) 2 else 1),
                    color(if (bad != null) "danger" else if (input.hasFocus()) "accent" else "border"),
                )
            }
            error.visibility = if (bad != null) View.VISIBLE else View.GONE
            error.text = when {
                bad == null -> ""
                EMOJI.containsMatchIn(bad) -> emojiError
                else -> characterError.replace("{0}", bad)
            }
            group.alpha = if (used) 1f else 0.35f
        }
    }

    private var visible = false
    private val login = Field(
        context, R.drawable.ic_user,
        InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS, View.AUTOFILL_HINT_USERNAME, false,
    )
    private val password = Field(
        context, R.drawable.ic_key,
        InputType.TYPE_TEXT_VARIATION_PASSWORD, View.AUTOFILL_HINT_PASSWORD, true,
    )
    private val fields = listOf(login, password)
    private val box = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        addView(login.group)
        addView(password.group)
        (password.group.layoutParams as LinearLayout.LayoutParams).topMargin = px(GAP)
    }

    init {
        for (field in fields) {
            field.input.addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: Editable?) {
                    field.paint()
                    report()
                }
            })
            field.input.setOnFocusChangeListener { _, _ -> field.paint() }
        }
        password.eye?.setOnClickListener { show(!visible) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "style" -> {
                    style(call.arguments as Map<*, *>)
                    result.success(null)
                }
                "read" -> result.success(listOf(login.input.text.toString(), password.input.text.toString()))
                "clear" -> {
                    // Cancel first so Android doesn't offer to save the credentials.
                    context.getSystemService(AutofillManager::class.java)?.cancel()
                    fields.forEach { it.input.text.clear() }
                    show(false)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun px(value: Int) = (value * dp + 0.5f).toInt()

    private fun show(on: Boolean) {
        visible = on
        val at = password.input.selectionEnd
        password.input.transformationMethod =
            if (on) HideReturnsTransformationMethod.getInstance() else PasswordTransformationMethod.getInstance()
        if (at >= 0) password.input.setSelection(at)
        password.paint()
    }

    private fun style(o: Map<*, *>) {
        @Suppress("UNCHECKED_CAST")
        colors = (o["colors"] as Map<String, Number>).mapValues { it.value.toInt() }
        allowed = o["allowed"] as String
        emojiError = o["emojiError"] as String
        characterError = o["characterError"] as String
        login.label.text = o["login"] as String
        login.input.hint = o["loginHint"] as String
        password.label.text = o["password"] as String
        password.input.hint = "••••••••••••"
        password.eye?.contentDescription = o["password"] as String
        login.used = o["useLogin"] as Boolean
        password.used = o["usePassword"] as Boolean
        fields.forEach { it.paint() }
        report()
    }

    private fun report() = channel.invokeMethod(
        "changed",
        listOf(login.input.length(), password.input.length(), login.badCharacter() != null, password.badCharacter() != null),
    )

    override fun getView(): View = box
    override fun dispose() = channel.setMethodCallHandler(null)

    private companion object {
        const val LABEL = 22
        const val ROW = 48
        const val ERROR = 18
        const val GAP = 12
        val EMOJI = Regex("\\p{Extended_Pictographic}")
    }
}

class LoginFieldsFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        LoginFieldsView(ContextThemeWrapper(context, R.style.LoginFields), messenger)
}
